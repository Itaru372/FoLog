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
#include <atomic>
#include <chrono>
#include <vector>
#include <string>
#include <TargetConditionals.h>
#if TARGET_OS_IOS
#include <os/proc.h>
#endif

static bool hasVisionBatchHeadroom() {
    constexpr size_t contextMiB = 256;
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
                int batch, llama_pos *past) {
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
                status = mtmd_helper_eval_chunk_single(vision, context, chunk, *past, 0, batch, i + 1 == count, past);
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

static void quietLog(enum ggml_log_level, const char *text, void *) { if (getenv("FOLOG_DIAGNOSTICS")) fputs(text, stderr); }

@implementation LFMNativeEngine {
    llama_model *_model;
    llama_context *_context;
    mtmd_context *_vision;
    std::atomic_bool _cancelled;
    std::chrono::steady_clock::time_point _deadline;
}
- (instancetype)init {
    if ((self = [super init])) {
        _cancelled = false;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ llama_log_set(quietLog, nullptr); mtmd_log_set(quietLog, nullptr); llama_backend_init(); });
    }
    return self;
}
- (void)dealloc {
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
    if (_vision) { mtmd_free(_vision); _vision = nullptr; }
    if (_context) { llama_free(_context); _context = nullptr; }
    if (_model) { llama_model_free(_model); _model = nullptr; }
}
+ (NSString *)imageMarker { return @(mtmd_default_marker()); }
- (BOOL)loadModel:(NSString *)model projector:(NSString *)projector useGPU:(BOOL)useGPU error:(NSError **)error {
    if (_context && _vision) return YES;
    auto mp = llama_model_default_params();
    mp.n_gpu_layers = useGPU ? 99 : 0;
    // A null pointer auto-selects GPUs, even when no layers are offloaded.
    ggml_backend_dev_t noDevices[] = {nullptr};
    if (!useGPU) mp.devices = noDevices;
    _model = llama_model_load_from_file(model.UTF8String, mp);
    if (!_model) return [self fail:@"AIモデルを読み込めませんでした" error:error];
    auto vp = mtmd_context_params_default();
    vp.use_gpu = useGPU; vp.n_threads = 4; vp.print_timings = false;
    vp.image_max_tokens = 1024;
    _vision = mtmd_init_from_file(projector.UTF8String, _model, vp);
    if (_vision && mtmd_support_vision(_vision)) {
        auto cp = llama_context_default_params();
        if (!useGPU) {
            cp.op_offload = false;
            cp.offload_kqv = false;
        }
        auto largerBatch = hasVisionBatchHeadroom();
        cp.n_ctx = 4096;
        cp.n_batch = largerBatch ? 576 : 512;
        cp.n_ubatch = largerBatch ? 288 : 256;
        cp.n_threads = 4; cp.n_threads_batch = 4;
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
    return YES;
}
- (void)cancel { _cancelled = true; }
- (NSString *)classifyRGB:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height error:(NSError **)error {
    std::string prompt = "<|im_start|>system\nInspect only visible desk activity. Do not infer concentration or understanding. Return JSON with activity, subject, and cue. Activity: study, work, reading, away, other, unknown. Subject: math, english, japanese, science, social, programming, creative, other, unknown. Cue: engaged, distracted, absent, unclear. Engaged means visible hands working or a person reading. Distracted requires clear unrelated activity; a phone may be a study tool. Absent requires a clearly empty workstation. Books alone do not prove engagement. When uncertain choose unknown and unclear.<|im_end|>\n<|im_start|>user\n";
    prompt += mtmd_default_marker();
    prompt += "\nClassify this image. JSON only.<|im_end|>\n<|im_start|>assistant\n<think>\n</think>\n";
    const char *grammar = R"GBNF(root ::= "{" ws "\"activity\"" ws ":" ws activity ws "," ws "\"subject\"" ws ":" ws subject ws "," ws "\"cue\"" ws ":" ws cue ws "}"
activity ::= "\"study\"" | "\"work\"" | "\"reading\"" | "\"away\"" | "\"other\"" | "\"unknown\""
subject ::= "\"math\"" | "\"english\"" | "\"japanese\"" | "\"science\"" | "\"social\"" | "\"programming\"" | "\"creative\"" | "\"other\"" | "\"unknown\""
cue ::= "\"engaged\"" | "\"distracted\"" | "\"absent\"" | "\"unclear\""
ws ::= [ \t\n\r]*
)GBNF";
    return [self generate:@(prompt.c_str()) rgb:rgb width:width height:height grammar:@(grammar) maxTokens:96 error:error];
}
- (NSString *)classifyScreenRGB:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height error:(NSError **)error {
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
    NSString *grammar = @"root ::= \"{\" ws \"\\\"screen\\\"\" ws \":\" ws screen ws \"}\"\nscreen ::= \"\\\"study\\\"\" | \"\\\"leisure\\\"\" | \"\\\"other\\\"\" | \"\\\"unclear\\\"\"\nws ::= [ \\t\\n\\r]*\n";
    return [self generate:@(prompt.c_str()) rgb:rgb width:width height:height grammar:grammar maxTokens:24 error:error];
}
- (NSString *)generate:(NSString *)text rgb:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height grammar:(NSString *)grammarText maxTokens:(NSInteger)maxTokens error:(NSError **)error {
    if (!_context || !_vision || (rgb && rgb.length != width * height * 3)) {
        [self fail:@"画像AIがまだ準備できていません" error:error]; return nil;
    }
    _cancelled = false;
    _deadline = std::chrono::steady_clock::now() + std::chrono::seconds(45);
    llama_memory_clear(llama_get_memory(_context), true);
    std::string prompt = text.UTF8String;
    auto bitmap = rgb ? mtmd_bitmap_init((uint32_t)width, (uint32_t)height, (const unsigned char *)rgb.bytes) : nullptr;
    auto chunks = mtmd_input_chunks_init();
    mtmd_input_text input = {prompt.c_str(), prompt.size(), true, true};
    const mtmd_bitmap *bitmaps[] = {bitmap};
    int status = mtmd_tokenize(_vision, chunks, &input, bitmaps, bitmap ? 1 : 0);
    llama_pos past = 0;
    const auto batch = llama_n_batch(_context);
#ifdef FOLOG_VISION_BENCHMARK
    const bool profile = shouldProfileVisionBenchmark();
    VisionProfile timings;
    if (profile && status == 0) status = timings.prefill(_vision, _context, chunks, batch, &past);
    else
#endif
    if (status == 0) status = mtmd_helper_eval_chunks(_vision, _context, chunks, 0, 0, batch, true, &past);
    mtmd_input_chunks_free(chunks);
    if (bitmap) mtmd_bitmap_free(bitmap);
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
#ifdef FOLOG_VISION_BENCHMARK
    if (profile) timings.report(VisionProfile::milliseconds(generationStart), tokens.size());
#endif
    llama_memory_clear(llama_get_memory(_context), true);
#ifdef FOLOG_VISION_BENCHMARK
    recordVisionBenchmarkTokens(tokens);
#endif
    // A reply that used its whole token budget is returned as far as it got; the caller reads what is there.
    const bool complete = result.find('}') != std::string::npos || (produced >= maxTokens && !result.empty());
    if (status != 0 || _cancelled || std::chrono::steady_clock::now() >= _deadline || !complete) {
        [self fail:@"この時間帯は判定できませんでした" error:error]; return nil;
    }
    return [[NSString alloc] initWithBytes:result.data() length:result.size() encoding:NSUTF8StringEncoding];
}
@end
