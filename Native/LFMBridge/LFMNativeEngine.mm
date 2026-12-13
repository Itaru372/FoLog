#import "LFMNativeEngine.h"
#if __has_include(<LFMRuntime/llama.h>)
#include <LFMRuntime/llama.h>
#include <LFMRuntime/mtmd.h>
#include <LFMRuntime/mtmd-helper.h>
#else
#include <llama.h>
#include <mtmd.h>
#include <mtmd-helper.h>
#endif
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstring>
#include <limits>
#include <string>
#include <vector>
#include <TargetConditionals.h>
#if TARGET_OS_IOS
#include <os/proc.h>
#endif
#include <sys/sysctl.h>

static bool hasVisionBatchHeadroom() {
    constexpr size_t contextMiB = 192;
    constexpr size_t extraBatchMiB = 24;
    constexpr size_t reserveMiB = 256;
    constexpr size_t requiredBytes = (contextMiB + extraBatchMiB + reserveMiB) * 1024 * 1024;
#ifdef FOLOG_VISION_BENCHMARK
    const size_t availableBytes = getenv("FOLOG_VISION_LOW_MEMORY") ? 0 : requiredBytes + 1;
#elif TARGET_OS_IOS
    const size_t availableBytes = os_proc_available_memory();
#else
    const size_t availableBytes = 0;
#endif
    return availableBytes > requiredBytes;
}

static int32_t optimalThreadCount(bool useGPU) {
    int32_t perfCores = 0;
    size_t size = sizeof(perfCores);
    if (sysctlbyname("hw.perflevel0.physicalcpu", &perfCores, &size, nullptr, 0) != 0 || perfCores <= 0) {
        return 4;
    }
    return useGPU ? std::clamp(perfCores, 2, 4) : std::clamp(perfCores, 2, 6);
}

#ifdef FOLOG_VISION_BENCHMARK
#include <cstdio>

void recordVisionBenchmarkTokens(const std::vector<llama_token> &tokens);
bool shouldProfileVisionBenchmark();

using BenchmarkClock = std::chrono::steady_clock;
struct VisionProfile {
    double encode = 0, imagePrefill = 0, textPrefill = 0;
    size_t imageTokens = 0, textTokens = 0;

    static double milliseconds(BenchmarkClock::time_point start) {
        return std::chrono::duration<double, std::milli>(BenchmarkClock::now() - start).count();
    }

    int prefill(mtmd_context *vision, llama_context *context, const mtmd_input_chunks *chunks,
                int batch, llama_pos *past, bool logitsLast) {
        const size_t count = mtmd_input_chunks_size(chunks);
        for (size_t i = 0; i < count; ++i) {
            const auto chunk = mtmd_input_chunks_get(chunks, i);
            int status;
            auto start = BenchmarkClock::now();
            if (mtmd_input_chunk_get_type(chunk) == MTMD_INPUT_CHUNK_TYPE_IMAGE) {
                imageTokens += mtmd_input_chunk_get_n_tokens(chunk);
                status = mtmd_encode_chunk(vision, chunk);
                encode += milliseconds(start);
                if (status) return status;
                start = BenchmarkClock::now();
                status = mtmd_helper_decode_image_chunk(vision, context, chunk, mtmd_get_output_embd(vision),
                                                        *past, 0, batch, past, nullptr, nullptr);
                llama_synchronize(context);
                imagePrefill += milliseconds(start);
            } else {
                textTokens += mtmd_input_chunk_get_n_tokens(chunk);
                status = mtmd_helper_eval_chunk_single(vision, context, chunk, *past, 0, batch, logitsLast && (i + 1 == count), past);
                llama_synchronize(context);
                textPrefill += milliseconds(start);
            }
            if (status) return status;
        }
        return 0;
    }

    void report(double generation, size_t generatedTokens) const {
        std::fprintf(stderr, "profile: image_encode_ms=%.3f image_prefill_ms=%.3f image_tokens=%zu text_prefill_ms=%.3f text_tokens=%zu generation_ms=%.3f generated_tokens=%zu ms_per_token=%.3f\n",
                     encode, imagePrefill, imageTokens, textPrefill, textTokens, generation, generatedTokens,
                     generatedTokens ? generation / generatedTokens : 0);
    }
};
#endif

namespace {

struct JumpOption {
    std::string label;
    std::vector<llama_token> suffixTokens;
};

struct JumpStage {
    std::vector<llama_token> prefixTokens;
    std::vector<JumpOption> options;
    bool valid() const { return !prefixTokens.empty() && !options.empty(); }
};

struct DeskJumpPlan {
    JumpStage activity;
    JumpStage subject;
    JumpStage cue;
    bool ready = false;
};

struct ScreenJumpPlan {
    JumpStage screen;
    bool ready = false;
};

struct PrefixCacheEntry {
    std::string key;
    llama_pos nPast = 0;
    std::vector<uint8_t> stateData;
};

std::vector<llama_token> tokenizeText(const llama_vocab *vocab, const std::string &text, bool addSpecial, bool parseSpecial) {
    const int needed = -llama_tokenize(vocab, text.c_str(), (int)text.size(), nullptr, 0, addSpecial, parseSpecial);
    if (needed <= 0) return {};
    std::vector<llama_token> tokens((size_t)needed);
    const int actual = llama_tokenize(vocab, text.c_str(), (int)text.size(), tokens.data(), needed, addSpecial, parseSpecial);
    if (actual < 0) return {};
    tokens.resize((size_t)actual);
    return tokens;
}

JumpStage buildJumpStage(const llama_vocab *vocab, const std::string &prefix, const std::vector<const char *> &labels, const std::string &suffix) {
    JumpStage stage;
    stage.prefixTokens = tokenizeText(vocab, prefix, false, false);
    if (stage.prefixTokens.empty()) return {};

    for (const char *label : labels) {
        std::vector<llama_token> combined = tokenizeText(vocab, prefix + label + suffix, false, false);
        if (combined.size() <= stage.prefixTokens.size()) return {};
        if (!std::equal(stage.prefixTokens.begin(), stage.prefixTokens.end(), combined.begin())) {
            return {};
        }
        JumpOption option;
        option.label = label;
        option.suffixTokens.assign(combined.begin() + (ptrdiff_t)stage.prefixTokens.size(), combined.end());
        if (option.suffixTokens.empty()) return {};
        stage.options.push_back(std::move(option));
    }
    return stage;
}

bool checkBoundaryContinuity(const llama_vocab *vocab, const std::string &left, const std::string &right) {
    auto combined = tokenizeText(vocab, left + right, false, false);
    auto leftToks = tokenizeText(vocab, left, false, false);
    auto rightToks = tokenizeText(vocab, right, false, false);
    if (leftToks.empty() || rightToks.empty() || combined.size() != leftToks.size() + rightToks.size()) return false;
    return std::equal(leftToks.begin(), leftToks.end(), combined.begin()) &&
           std::equal(rightToks.begin(), rightToks.end(), combined.begin() + (ptrdiff_t)leftToks.size());
}

} // namespace

static void quietLog(enum ggml_log_level, const char *text, void *) { if (getenv("FOLOG_DIAGNOSTICS")) fputs(text, stderr); }

@implementation LFMNativeEngine {
    llama_model *_model;
    llama_context *_context;
    mtmd_context *_vision;
    std::atomic_bool _cancelled;
    std::chrono::steady_clock::time_point _deadline;
    std::vector<PrefixCacheEntry> _prefixCache;
    std::string _livePrefixKey;
    llama_pos _livePrefixPast;
    llama_batch _scratchBatch;
    int32_t _scratchBatchCapacity;
    bool _scratchBatchInitialized;
    DeskJumpPlan _deskPlan;
    ScreenJumpPlan _screenPlan;
}
- (instancetype)init {
    if ((self = [super init])) {
        _cancelled = false;
        _livePrefixPast = 0;
        _scratchBatchCapacity = 0;
        _scratchBatchInitialized = false;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ llama_log_set(quietLog, nullptr); mtmd_log_set(quietLog, nullptr); llama_backend_init(); });
    }
    return self;
}
- (void)releaseScratchBatch {
    if (_scratchBatchInitialized) {
        llama_batch_free(_scratchBatch);
        _scratchBatchInitialized = false;
        _scratchBatchCapacity = 0;
    }
}
- (void)dealloc {
    _prefixCache.clear();
    _livePrefixKey.clear();
    _livePrefixPast = 0;
    [self releaseScratchBatch];
    if (_vision) mtmd_free(_vision);
    if (_context) llama_free(_context);
    if (_model) llama_model_free(_model);
}
- (BOOL)fail:(NSString *)message error:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:@"FoLog.LFM" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}
- (BOOL)loadModel:(NSString *)model projector:(NSString *)projector error:(NSError **)error {
    return [self loadModel:model projector:projector useGPU:YES error:error];
}
- (void)unload {
    _prefixCache.clear();
    _livePrefixKey.clear();
    _livePrefixPast = 0;
    [self releaseScratchBatch];
    _deskPlan = DeskJumpPlan{};
    _screenPlan = ScreenJumpPlan{};
    if (_vision) { mtmd_free(_vision); _vision = nullptr; }
    if (_context) { llama_free(_context); _context = nullptr; }
    if (_model) { llama_model_free(_model); _model = nullptr; }
}

- (void)buildJumpPlans {
    _deskPlan = DeskJumpPlan{};
    _screenPlan = ScreenJumpPlan{};
    if (!_model) return;
    const llama_vocab *vocab = llama_model_get_vocab(_model);
    if (!vocab) return;

    _deskPlan.activity = buildJumpStage(vocab, "{\"activity\":\"",
        {"study", "work", "reading", "away", "other", "unknown"}, "\",\"subject\":\"");
    _deskPlan.subject = buildJumpStage(vocab, "\",\"subject\":\"",
        {"math", "english", "japanese", "science", "social", "programming", "creative", "other", "unknown"}, "\",\"cue\":\"");
    _deskPlan.cue = buildJumpStage(vocab, "\",\"cue\":\"",
        {"engaged", "distracted", "absent", "unclear"}, "\"}");

    _deskPlan.ready = _deskPlan.activity.valid() && _deskPlan.subject.valid() && _deskPlan.cue.valid() &&
        checkBoundaryContinuity(vocab, "\n", "{\"activity\":\"") &&
        checkBoundaryContinuity(vocab, "{\"activity\":\"study", "\",\"subject\":\"math") &&
        checkBoundaryContinuity(vocab, "\",\"subject\":\"math", "\",\"cue\":\"engaged\"}");

    _screenPlan.screen = buildJumpStage(vocab, "{\"screen\":\"",
        {"study", "leisure", "other", "unclear"}, "\"}");
    _screenPlan.ready = _screenPlan.screen.valid() &&
        checkBoundaryContinuity(vocab, "\n", "{\"screen\":\"");
}

- (BOOL)loadModel:(NSString *)model projector:(NSString *)projector useGPU:(BOOL)useGPU error:(NSError **)error {
    if (_context && _vision) return YES;
    _prefixCache.clear();
    auto mp = llama_model_default_params();
    mp.n_gpu_layers = useGPU ? 99 : 0;
    // A null pointer auto-selects GPUs, even when no layers are offloaded.
    ggml_backend_dev_t noDevices[] = {nullptr};
    if (!useGPU) mp.devices = noDevices;
    _model = llama_model_load_from_file(model.UTF8String, mp);
    if (!_model) return [self fail:@"AIモデルを読み込めませんでした" error:error];
    const int32_t threads = optimalThreadCount(useGPU);
    auto vp = mtmd_context_params_default();
    vp.use_gpu = useGPU;
    vp.n_threads = threads;
    vp.print_timings = false;
    vp.warmup = false;
    vp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO;
    vp.image_max_tokens = 576;
    _vision = mtmd_init_from_file(projector.UTF8String, _model, vp);
    if (_vision && mtmd_support_vision(_vision)) {
        auto cp = llama_context_default_params();
        auto largerBatch = hasVisionBatchHeadroom();
        cp.n_ctx = 1536;
        cp.n_batch = largerBatch ? 576 : 512;
        cp.n_ubatch = largerBatch ? 288 : 256;
        cp.n_threads = threads;
        cp.n_threads_batch = threads;
        cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO;
        cp.offload_kqv = useGPU;
        cp.op_offload = useGPU;
#ifndef FOLOG_VISION_BENCHMARK
        cp.no_perf = true;
#endif
        cp.abort_callback = [](void *data) {
            LFMNativeEngine *engine = (__bridge LFMNativeEngine *)data;
            return engine->_cancelled.load() || std::chrono::steady_clock::now() > engine->_deadline;
        };
        cp.abort_callback_data = (__bridge void *)self;
        _deadline = std::chrono::steady_clock::now() + std::chrono::minutes(3);
        _context = llama_init_from_model(_model, cp);
    }
    if (!_context) {
        if (_vision) { mtmd_free(_vision); _vision = nullptr; }
        llama_model_free(_model); _model = nullptr;
        return [self fail:@"画像AIを準備できませんでした" error:error];
    }
    [self releaseScratchBatch];
    _scratchBatchCapacity = std::max<int32_t>(1, (int32_t)llama_n_batch(_context));
    _scratchBatch = llama_batch_init(_scratchBatchCapacity, 0, 1);
    _scratchBatchInitialized = true;
    [self buildJumpPlans];
    return YES;
}
- (void)cancel { _cancelled = true; }

- (int)evalTokens:(const std::vector<llama_token> &)tokens past:(llama_pos *)past logitsLast:(bool)logitsLast {
    if (tokens.empty()) return 0;
    const int32_t maxBatch = std::max<int32_t>(1, _scratchBatchInitialized ? _scratchBatchCapacity : (int32_t)llama_n_batch(_context));
    size_t offset = 0;
    while (offset < tokens.size()) {
        const int32_t chunk = (int32_t)std::min<size_t>((size_t)maxBatch, tokens.size() - offset);
        llama_batch batch = _scratchBatchInitialized ? _scratchBatch : llama_batch_init(chunk, 0, 1);
        for (int32_t i = 0; i < chunk; ++i) {
            batch.token[i] = tokens[offset + (size_t)i];
            batch.pos[i] = (*past)++;
            batch.n_seq_id[i] = 1;
            batch.seq_id[i][0] = 0;
            batch.logits[i] = (logitsLast && (offset + (size_t)i + 1 == tokens.size())) ? 1 : 0;
        }
        batch.n_tokens = chunk;
        int status = llama_decode(_context, batch);
        if (!_scratchBatchInitialized) llama_batch_free(batch);
        if (status != 0) return status;
        offset += (size_t)chunk;
    }
    return 0;
}

- (int)prefillPrompt:(const std::string &)prompt rgb:(nullable NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height past:(llama_pos *)past logitsLast:(bool)logitsLast
#ifdef FOLOG_VISION_BENCHMARK
profile:(VisionProfile *)profilePtr
#endif
{
    static const char *kSplitMarker = "<|im_end|>\n<|im_start|>user\n";
    const size_t splitPos = prompt.find(kSplitMarker);
    const bool canSplit = (splitPos != std::string::npos);
    std::string prefix;
    std::string suffix;
    if (canSplit) {
        const size_t boundary = splitPos + std::strlen(kSplitMarker);
        prefix = prompt.substr(0, boundary);
        suffix = prompt.substr(boundary);
    }

    llama_memory_t mem = llama_get_memory(_context);
    *past = 0;
    bool restoredFromCache = false;
    if (canSplit && !prefix.empty() && _livePrefixKey == prefix && _livePrefixPast > 0) {
        if (llama_memory_seq_rm(mem, 0, _livePrefixPast, -1)) {
            *past = _livePrefixPast;
            restoredFromCache = true;
        } else {
            _livePrefixKey.clear();
            _livePrefixPast = 0;
        }
    }

    if (!restoredFromCache) {
        llama_memory_clear(mem, false);
        _livePrefixKey.clear();
        _livePrefixPast = 0;

        if (canSplit && !prefix.empty()) {
            for (size_t i = 0; i < _prefixCache.size(); ++i) {
                if (_prefixCache[i].key == prefix && !_prefixCache[i].stateData.empty()) {
                    const size_t restored = llama_state_seq_set_data_ext(_context, _prefixCache[i].stateData.data(), _prefixCache[i].stateData.size(), 0, LLAMA_STATE_SEQ_FLAGS_NONE);
                    if (restored > 0) {
                        *past = _prefixCache[i].nPast;
                        _livePrefixKey = prefix;
                        _livePrefixPast = *past;
                        restoredFromCache = true;
                        if (i + 1 < _prefixCache.size()) {
                            auto entry = std::move(_prefixCache[i]);
                            _prefixCache.erase(_prefixCache.begin() + (ptrdiff_t)i);
                            _prefixCache.push_back(std::move(entry));
                        }
                    } else {
                        _prefixCache.erase(_prefixCache.begin() + (ptrdiff_t)i);
                        llama_memory_clear(mem, false);
                    }
                    break;
                }
            }
        }
    }

    if (canSplit && !restoredFromCache && !prefix.empty()) {
        const llama_vocab *vocab = llama_model_get_vocab(_model);
        std::vector<llama_token> prefixTokens = tokenizeText(vocab, prefix, true, true);
        if (!prefixTokens.empty()) {
            int pStatus = [self evalTokens:prefixTokens past:past logitsLast:false];
            if (pStatus != 0) return pStatus;
#ifdef FOLOG_VISION_BENCHMARK
            if (profilePtr) profilePtr->textTokens += prefixTokens.size();
#endif
            _livePrefixKey = prefix;
            _livePrefixPast = *past;
            constexpr size_t kMaxCacheBytes = 64 * 1024 * 1024;
            const size_t stateSize = llama_state_seq_get_size_ext(_context, 0, LLAMA_STATE_SEQ_FLAGS_NONE);
            if (stateSize > 0 && stateSize <= kMaxCacheBytes) {
                std::vector<uint8_t> buffer(stateSize);
                const size_t written = llama_state_seq_get_data_ext(_context, buffer.data(), buffer.size(), 0, LLAMA_STATE_SEQ_FLAGS_NONE);
                if (written > 0) {
                    buffer.resize(written);
                    if (_prefixCache.size() >= 2) _prefixCache.erase(_prefixCache.begin());
                    _prefixCache.push_back(PrefixCacheEntry{prefix, *past, std::move(buffer)});
                }
            }
            restoredFromCache = true;
        }
    }

    const std::string &activeText = restoredFromCache ? suffix : prompt;
    const bool addSpecial = !restoredFromCache;
    auto bitmap = rgb ? mtmd_bitmap_init((uint32_t)width, (uint32_t)height, (const unsigned char *)rgb.bytes) : nullptr;
    auto chunks = mtmd_input_chunks_init();
    mtmd_input_text input = {activeText.c_str(), activeText.size(), addSpecial, true};
    const mtmd_bitmap *bitmaps[] = {bitmap};
    int status = mtmd_tokenize(_vision, chunks, &input, bitmaps, bitmap ? 1 : 0);
    const auto batch = llama_n_batch(_context);
#ifdef FOLOG_VISION_BENCHMARK
    if (profilePtr && status == 0) status = profilePtr->prefill(_vision, _context, chunks, batch, past, logitsLast);
    else
#endif
    if (status == 0) status = mtmd_helper_eval_chunks(_vision, _context, chunks, *past, 0, batch, logitsLast, past);
    mtmd_input_chunks_free(chunks);
    if (bitmap) mtmd_bitmap_free(bitmap);
    return status;
}

// Resolves one JumpStage by evaluating only the allowed candidate tokens at each branching point.
// When `decodeTail` is YES, all remaining deterministic suffix tokens (including the bridge to the next stage)
// are decoded in a single batched `llama_decode` call.
- (const JumpOption *)resolveStage:(const JumpStage &)stage decodeTail:(BOOL)decodeTail past:(llama_pos *)past tokensOut:(std::vector<llama_token> *)tokensOut statusOut:(int *)statusOut {
    std::vector<const JumpOption *> active;
    active.reserve(stage.options.size());
    for (const auto &opt : stage.options) active.push_back(&opt);

    size_t depth = 0;
    size_t decodedCount = 0;
    while (active.size() > 1 && *statusOut == 0 && !_cancelled && std::chrono::steady_clock::now() < _deadline) {
        const float *logits = llama_get_logits_ith(_context, -1);
        if (!logits) { *statusOut = 1; return nullptr; }

        llama_token bestToken = LLAMA_TOKEN_NULL;
        float bestScore = -std::numeric_limits<float>::infinity();
        for (const JumpOption *opt : active) {
            if (depth >= opt->suffixTokens.size()) continue;
            const llama_token candidate = opt->suffixTokens[depth];
            const float score = logits[candidate];
            if (score > bestScore) {
                bestScore = score;
                bestToken = candidate;
            }
        }
        if (bestToken == LLAMA_TOKEN_NULL) { *statusOut = 1; return nullptr; }

        std::vector<const JumpOption *> next;
        for (const JumpOption *opt : active) {
            if (depth < opt->suffixTokens.size() && opt->suffixTokens[depth] == bestToken) {
                next.push_back(opt);
            }
        }
        active.swap(next);
        ++depth;

        if (active.size() > 1) {
            *statusOut = [self evalTokens:std::vector<llama_token>{bestToken} past:past logitsLast:true];
            decodedCount = depth;
        }
    }
    if (*statusOut != 0 || active.empty()) return nullptr;
    const JumpOption *chosen = active.front();
    if (tokensOut) {
        tokensOut->insert(tokensOut->end(), chosen->suffixTokens.begin(), chosen->suffixTokens.end());
    }
    if (decodeTail && decodedCount < chosen->suffixTokens.size()) {
        std::vector<llama_token> tail(chosen->suffixTokens.begin() + (ptrdiff_t)decodedCount, chosen->suffixTokens.end());
        *statusOut = [self evalTokens:tail past:past logitsLast:true];
    }
    return chosen;
}

- (BOOL)finishInferenceWithStatus:(int)status
#ifdef FOLOG_VISION_BENCHMARK
                          profile:(const VisionProfile *)profilePtr
                            start:(BenchmarkClock::time_point)generationStart
                           tokens:(const std::vector<llama_token> *)tokensPtr
#endif
                            error:(NSError **)error {
#ifdef FOLOG_VISION_BENCHMARK
    if (profilePtr) profilePtr->report(VisionProfile::milliseconds(generationStart), tokensPtr ? tokensPtr->size() : 0);
    if (tokensPtr) recordVisionBenchmarkTokens(*tokensPtr);
#endif
    if (status != 0 || _cancelled || std::chrono::steady_clock::now() >= _deadline) {
        llama_memory_clear(llama_get_memory(_context), false);
        _livePrefixKey.clear();
        _livePrefixPast = 0;
        [self fail:@"この時間帯は判定できませんでした" error:error];
        return NO;
    }
    return YES;
}

- (NSString *)classifyRGB:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height error:(NSError **)error {
    if (!_context || !_vision || rgb.length != width * height * 3) {
        [self fail:@"画像AIがまだ準備できていません" error:error]; return nil;
    }
    std::string prompt = "<|im_start|>system\nInspect only visible desk activity. Do not infer concentration or understanding. Return JSON with activity, subject, and cue. Activity: study, work, reading, away, other, unknown. Subject: math, english, japanese, science, social, programming, creative, other, unknown. Cue: engaged, distracted, absent, unclear. Engaged means visible hands working or a person reading. Distracted requires clear unrelated activity; a phone may be a study tool. Absent requires a clearly empty workstation. Books alone do not prove engagement. When uncertain choose unknown and unclear.<|im_end|>\n<|im_start|>user\n";
    prompt += mtmd_default_marker();
    prompt += "\nClassify this image. JSON only.<|im_end|>\n<|im_start|>assistant\n<think>\n</think>\n";

    if (!_deskPlan.ready) {
        const char *grammar = R"GBNF(root ::= "{" ws "\"activity\"" ws ":" ws activity ws "," ws "\"subject\"" ws ":" ws subject ws "," ws "\"cue\"" ws ":" ws cue ws "}"
activity ::= "\"study\"" | "\"work\"" | "\"reading\"" | "\"away\"" | "\"other\"" | "\"unknown\""
subject ::= "\"math\"" | "\"english\"" | "\"japanese\"" | "\"science\"" | "\"social\"" | "\"programming\"" | "\"creative\"" | "\"other\"" | "\"unknown\""
cue ::= "\"engaged\"" | "\"distracted\"" | "\"absent\"" | "\"unclear\""
ws ::= [ \t\n\r]*
)GBNF";
        return [self generate:@(prompt.c_str()) rgb:rgb width:width height:height grammar:@(grammar) maxTokens:96 error:error];
    }

    _cancelled = false;
    _deadline = std::chrono::steady_clock::now() + std::chrono::seconds(45);
    prompt += "{\"activity\":\"";

    llama_pos past = 0;
#ifdef FOLOG_VISION_BENCHMARK
    const bool profile = shouldProfileVisionBenchmark();
    VisionProfile timings;
    int status = [self prefillPrompt:prompt rgb:rgb width:width height:height past:&past logitsLast:true profile:(profile ? &timings : nullptr)];
    auto generationStart = BenchmarkClock::now();
    std::vector<llama_token> tokens = _deskPlan.activity.prefixTokens;
    std::vector<llama_token> *tokensPtr = &tokens;
#else
    int status = [self prefillPrompt:prompt rgb:rgb width:width height:height past:&past logitsLast:true];
    std::vector<llama_token> *tokensPtr = nullptr;
#endif

    const JumpOption *act = (status == 0) ? [self resolveStage:_deskPlan.activity decodeTail:YES past:&past tokensOut:tokensPtr statusOut:&status] : nullptr;
    const JumpOption *sub = (status == 0 && act) ? [self resolveStage:_deskPlan.subject decodeTail:YES past:&past tokensOut:tokensPtr statusOut:&status] : nullptr;
    const JumpOption *cue = (status == 0 && sub) ? [self resolveStage:_deskPlan.cue decodeTail:NO past:&past tokensOut:tokensPtr statusOut:&status] : nullptr;
    if (!act || !sub || !cue) status = 1;

    if (![self finishInferenceWithStatus:status
#ifdef FOLOG_VISION_BENCHMARK
                                 profile:(profile ? &timings : nullptr)
                                   start:generationStart
                                  tokens:&tokens
#endif
                                   error:error]) {
        return nil;
    }
    return [NSString stringWithFormat:@"{\"activity\":\"%s\",\"subject\":\"%s\",\"cue\":\"%s\"}",
            act->label.c_str(), sub->label.c_str(), cue->label.c_str()];
}

- (NSString *)classifyScreenRGB:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height error:(NSError **)error {
    if (!_context || !_vision || rgb.length != width * height * 3) {
        [self fail:@"画像AIがまだ準備できていません" error:error]; return nil;
    }
    std::string prompt = "<|im_start|>system\n"
        "Classify what this phone screenshot is being used for during a study session. Return JSON with one field, screen.\n"
        "study: learning or schoolwork, such as textbooks, notes, dictionaries, translation, search results or articles about a school topic, lecture or explanation videos, coding, calculators, documents, slides, or a study timer.\n"
        "leisure: entertainment or social use, such as short videos, games, social media feeds, shopping, comics, browsing entertainment videos or music, or casual chat.\n"
        "other: the home screen, lock screen, settings, system dialogs, a notice that an app is restricted, or anything that is neither.\n"
        "unclear: a blank or unreadable image.\n"
        "A video or web page is study only when its visible content is educational. When uncertain choose other.<|im_end|>\n"
        "<|im_start|>user\n";
    prompt += mtmd_default_marker();
    prompt += "\nClassify this screenshot. JSON only.<|im_end|>\n<|im_start|>assistant\n<think>\n</think>\n";

    if (!_screenPlan.ready) {
        NSString *grammar = @"root ::= \"{\" ws \"\\\"screen\\\"\" ws \":\" ws screen ws \"}\"\nscreen ::= \"\\\"study\\\"\" | \"\\\"leisure\\\"\" | \"\\\"other\\\"\" | \"\\\"unclear\\\"\"\nws ::= [ \\t\\n\\r]*\n";
        return [self generate:@(prompt.c_str()) rgb:rgb width:width height:height grammar:grammar maxTokens:24 error:error];
    }

    _cancelled = false;
    _deadline = std::chrono::steady_clock::now() + std::chrono::seconds(45);
    prompt += "{\"screen\":\"";

    llama_pos past = 0;
#ifdef FOLOG_VISION_BENCHMARK
    const bool profile = shouldProfileVisionBenchmark();
    VisionProfile timings;
    int status = [self prefillPrompt:prompt rgb:rgb width:width height:height past:&past logitsLast:true profile:(profile ? &timings : nullptr)];
    auto generationStart = BenchmarkClock::now();
    std::vector<llama_token> tokens = _screenPlan.screen.prefixTokens;
    std::vector<llama_token> *tokensPtr = &tokens;
#else
    int status = [self prefillPrompt:prompt rgb:rgb width:width height:height past:&past logitsLast:true];
    std::vector<llama_token> *tokensPtr = nullptr;
#endif

    const JumpOption *verdict = (status == 0) ? [self resolveStage:_screenPlan.screen decodeTail:NO past:&past tokensOut:tokensPtr statusOut:&status] : nullptr;
    if (!verdict) status = 1;

    if (![self finishInferenceWithStatus:status
#ifdef FOLOG_VISION_BENCHMARK
                                 profile:(profile ? &timings : nullptr)
                                   start:generationStart
                                  tokens:&tokens
#endif
                                   error:error]) {
        return nil;
    }
    return [NSString stringWithFormat:@"{\"screen\":\"%s\"}", verdict->label.c_str()];
}

- (NSString *)generate:(NSString *)text rgb:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height grammar:(NSString *)grammarText maxTokens:(NSInteger)maxTokens error:(NSError **)error {
    if (!_context || !_vision || (rgb && rgb.length != width * height * 3)) {
        [self fail:@"画像AIがまだ準備できていません" error:error]; return nil;
    }
    _cancelled = false;
    _deadline = std::chrono::steady_clock::now() + std::chrono::seconds(45);
    std::string prompt = text.UTF8String;
    llama_pos past = 0;
#ifdef FOLOG_VISION_BENCHMARK
    const bool profile = shouldProfileVisionBenchmark();
    VisionProfile timings;
    int status = [self prefillPrompt:prompt rgb:rgb width:width height:height past:&past logitsLast:true profile:(profile ? &timings : nullptr)];
#else
    int status = [self prefillPrompt:prompt rgb:rgb width:width height:height past:&past logitsLast:true];
#endif
    std::string result;
    auto vocab = llama_model_get_vocab(_model);
    auto sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
    auto constraint = llama_sampler_init_grammar(vocab, grammarText.UTF8String, "root");
    if (!constraint) status = 1;
    else llama_sampler_chain_add(sampler, constraint);
    llama_sampler_chain_add(sampler, llama_sampler_init_greedy());
#ifdef FOLOG_VISION_BENCHMARK
    std::vector<llama_token> tokens;
    tokens.reserve(maxTokens);
    auto generationStart = BenchmarkClock::now();
#endif
    NSInteger produced = 0;
    for (; status == 0 && produced < maxTokens && !_cancelled && std::chrono::steady_clock::now() < _deadline; ++produced) {
        auto token = llama_sampler_sample(sampler, _context, -1);
#ifdef FOLOG_VISION_BENCHMARK
        tokens.push_back(token);
#endif
        if (llama_vocab_is_eog(vocab, token)) break;
        char piece[128];
        int n = llama_token_to_piece(vocab, token, piece, sizeof(piece), 0, true);
        if (n > 0) result.append(piece, n);
        if (result.find('}') != std::string::npos) break;
        auto batch = llama_batch_get_one(&token, 1);
        status = llama_decode(_context, batch);
    }
    llama_sampler_free(sampler);
    // A reply that used its whole token budget is returned as far as it got; the caller reads what is there.
    const bool complete = result.find('}') != std::string::npos || (produced >= maxTokens && !result.empty());
    if (!complete) status = 1;
    if (![self finishInferenceWithStatus:status
#ifdef FOLOG_VISION_BENCHMARK
                                 profile:(profile ? &timings : nullptr)
                                   start:generationStart
                                  tokens:&tokens
#endif
                                   error:error]) {
        return nil;
    }
    return [[NSString alloc] initWithBytes:result.data() length:result.size() encoding:NSUTF8StringEncoding];
}
@end
