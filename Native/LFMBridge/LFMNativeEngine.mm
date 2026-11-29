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

#ifdef FOLOG_VISION_BENCHMARK
void recordVisionBenchmarkTokens(const std::vector<llama_token> &tokens);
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
    if (_context && _vision) return YES;
    auto mp = llama_model_default_params();
    mp.n_gpu_layers = 99;
    _model = llama_model_load_from_file(model.UTF8String, mp);
    if (!_model) return [self fail:@"AIモデルを読み込めませんでした" error:error];
    auto cp = llama_context_default_params();
    cp.n_ctx = 4096; cp.n_batch = 512; cp.n_ubatch = 256;
    cp.n_threads = 4; cp.n_threads_batch = 4;
    cp.abort_callback = [](void *data) {
        LFMNativeEngine *engine = (__bridge LFMNativeEngine *)data;
        return engine->_cancelled.load() || std::chrono::steady_clock::now() > engine->_deadline;
    };
    cp.abort_callback_data = (__bridge void *)self;
    _deadline = std::chrono::steady_clock::now() + std::chrono::minutes(3);
    _context = llama_init_from_model(_model, cp);
    auto vp = mtmd_context_params_default();
    vp.use_gpu = true; vp.n_threads = 4; vp.print_timings = false;
    vp.image_max_tokens = 1024;
    _vision = mtmd_init_from_file(projector.UTF8String, _model, vp);
    if (!_context || !_vision || !mtmd_support_vision(_vision)) {
        if (_vision) { mtmd_free(_vision); _vision = nullptr; }
        if (_context) { llama_free(_context); _context = nullptr; }
        llama_model_free(_model); _model = nullptr;
        return [self fail:@"画像AIを準備できませんでした" error:error];
    }
    return YES;
}
- (void)cancel { _cancelled = true; }
- (NSString *)classifyRGB:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height error:(NSError **)error {
    if (!_context || !_vision || rgb.length != width * height * 3) {
        [self fail:@"画像AIがまだ準備できていません" error:error]; return nil;
    }
    _cancelled = false;
    _deadline = std::chrono::steady_clock::now() + std::chrono::seconds(45);
    llama_memory_clear(llama_get_memory(_context), true);
    std::string prompt = "<|im_start|>system\nInspect only visible desk activity. Do not infer concentration or understanding. Return JSON with activity, subject, and cue. Activity: study, work, reading, away, other, unknown. Subject: math, english, japanese, science, social, programming, creative, other, unknown. Cue: engaged, distracted, absent, unclear. Engaged means visible hands working or a person reading. Distracted requires clear unrelated activity; a phone may be a study tool. Absent requires a clearly empty workstation. Books alone do not prove engagement. When uncertain choose unknown and unclear.<|im_end|>\n<|im_start|>user\n";
    prompt += mtmd_default_marker();
    prompt += "\nClassify this image. JSON only.<|im_end|>\n<|im_start|>assistant\n<think>\n</think>\n";
    auto bitmap = mtmd_bitmap_init((uint32_t)width, (uint32_t)height, (const unsigned char *)rgb.bytes);
    auto chunks = mtmd_input_chunks_init();
    mtmd_input_text input = {prompt.c_str(), prompt.size(), true, true};
    const mtmd_bitmap *bitmaps[] = {bitmap};
    int status = mtmd_tokenize(_vision, chunks, &input, bitmaps, 1);
    llama_pos past = 0;
    if (status == 0) status = mtmd_helper_eval_chunks(_vision, _context, chunks, 0, 0, 512, true, &past);
    mtmd_input_chunks_free(chunks);
    mtmd_bitmap_free(bitmap);
    std::string result;
    auto vocab = llama_model_get_vocab(_model);
    auto sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
    const char *grammar = R"GBNF(root ::= "{" ws "\"activity\"" ws ":" ws activity ws "," ws "\"subject\"" ws ":" ws subject ws "," ws "\"cue\"" ws ":" ws cue ws "}"
activity ::= "\"study\"" | "\"work\"" | "\"reading\"" | "\"away\"" | "\"other\"" | "\"unknown\""
subject ::= "\"math\"" | "\"english\"" | "\"japanese\"" | "\"science\"" | "\"social\"" | "\"programming\"" | "\"creative\"" | "\"other\"" | "\"unknown\""
cue ::= "\"engaged\"" | "\"distracted\"" | "\"absent\"" | "\"unclear\""
ws ::= [ \t\n\r]*
)GBNF";
    llama_sampler_chain_add(sampler, llama_sampler_init_grammar(vocab, grammar, "root"));
    llama_sampler_chain_add(sampler, llama_sampler_init_greedy());
#ifdef FOLOG_VISION_BENCHMARK
    std::vector<llama_token> tokens;
    tokens.reserve(96);
#endif
    for (int i = 0; status == 0 && i < 96 && !_cancelled && std::chrono::steady_clock::now() < _deadline; ++i) {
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
    llama_memory_clear(llama_get_memory(_context), true);
#ifdef FOLOG_VISION_BENCHMARK
    recordVisionBenchmarkTokens(tokens);
#endif
    if (status != 0 || _cancelled || std::chrono::steady_clock::now() >= _deadline || result.find('}') == std::string::npos) {
        [self fail:@"この時間帯は判定できませんでした" error:error]; return nil;
    }
    return [[NSString alloc] initWithBytes:result.data() length:result.size() encoding:NSUTF8StringEncoding];
}
@end
