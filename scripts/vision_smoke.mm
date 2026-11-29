#import "LFMNativeEngine.h"
#include <llama.h>
#include <chrono>
#include <cstdio>
#include <vector>

using Clock = std::chrono::steady_clock;
static constexpr int side = 768;
static NSMutableArray<NSNumber *> *sampledTokens;
static bool profileCall;

bool shouldProfileVisionBenchmark() { return profileCall; }

void recordVisionBenchmarkTokens(const std::vector<llama_token> &tokens) {
    sampledTokens = [NSMutableArray arrayWithCapacity:tokens.size()];
    for (auto token : tokens) [sampledTokens addObject:@(token)];
}

static double elapsed(Clock::time_point start) {
    return std::chrono::duration<double>(Clock::now() - start).count();
}

struct Image {
    NSMutableData *rgb = [NSMutableData dataWithLength:side * side * 3];
    void rect(int x, int y, int w, int h, uint8_t r, uint8_t g, uint8_t b) {
        auto out = static_cast<uint8_t *>(rgb.mutableBytes);
        for (int row = y; row < y + h; ++row) {
            for (int col = x; col < x + w; ++col) {
                auto p = out + (row * side + col) * 3;
                p[0] = r; p[1] = g; p[2] = b;
            }
        }
    }
    void lines(int x, int y, int w, int rows, uint8_t gray) {
        for (int row = 0; row < rows; ++row) {
            for (int word = 0; word < w / 40; ++word) {
                int width = 10 + (row * 31 + word * 13) % 25;
                rect(x + word * 40, y + row * 18, width, 3, gray, gray, gray);
            }
        }
    }
};

static NSData *fixture(NSString *name) {
    Image image;
    for (int y = 0; y < side; ++y) {
        int grain = (y * 29 + y / 9) % 14;
        image.rect(0, y, side, 1, 133 + grain, 96 + grain, 63 + grain);
    }
    if ([name isEqualToString:@"desk"]) {
        image.rect(110, 125, 428, 525, 250, 250, 241);
        image.lines(150, 180, 340, 23, 110);
        image.rect(556, 242, 16, 274, 236, 173, 45);
        image.rect(556, 516, 16, 19, 42, 42, 42);
    } else if ([name isEqualToString:@"book"]) {
        image.rect(70, 146, 628, 450, 85, 53, 34);
        image.rect(80, 154, 303, 430, 244, 235, 211);
        image.rect(387, 154, 301, 430, 255, 245, 221);
        image.lines(110, 192, 240, 19, 95);
        image.lines(419, 192, 240, 19, 95);
    } else if ([name isEqualToString:@"screen"]) {
        image.rect(120, 92, 528, 335, 24, 25, 29);
        image.rect(137, 109, 494, 299, 32, 46, 67);
        image.lines(161, 130, 420, 14, 193);
        image.rect(116, 431, 536, 230, 69, 73, 80);
        for (int y = 452; y < 575; y += 27) {
            for (int x = 149; x < 604; x += 38) image.rect(x, y, 28, 18, 32, 35, 42);
        }
        image.rect(295, 598, 178, 48, 132, 134, 141);
    } else if ([name isEqualToString:@"occluded"]) {
        for (int y = 0; y < side; ++y) {
            int shade = 14 + y / 64;
            image.rect(0, y, side, 1, shade, shade, shade);
        }
    }
    return image.rgb;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3) return 2;
        NSArray<NSString *> *names = @[@"desk", @"book", @"screen", @"away", @"occluded"];
        NSMutableArray<NSData *> *images = [NSMutableArray array];
        for (NSString *name in names) [images addObject:fixture(name)];
        LFMNativeEngine *engine = [LFMNativeEngine new];
        NSError *error = nil;
        auto start = Clock::now();
        if (![engine loadModel:@(argv[1]) projector:@(argv[2]) error:&error]) {
            fprintf(stderr, "load failed: %s\n", error.localizedDescription.UTF8String);
            return 3;
        }
        double loadSeconds = elapsed(start);
        NSMutableArray *samples = [NSMutableArray array];
        const bool profile = getenv("FOLOG_VISION_PROFILE") != nullptr;
        for (NSUInteger i = 0; i < (profile ? 2 : names.count); ++i) {
            profileCall = profile && i == 1;
            sampledTokens = nil;
            start = Clock::now();
            NSString *result = [engine classifyRGB:images[i] width:side height:side error:&error];
            double seconds = elapsed(start);
            if (!result || !sampledTokens.count) {
                fprintf(stderr, "%s inference failed: %s\n", names[i].UTF8String,
                        error.localizedDescription.UTF8String ?: "no sampled tokens");
                return 4;
            }
            NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:[result dataUsingEncoding:NSUTF8StringEncoding]
                                                                    options:0 error:&error];
            if (![parsed isKindOfClass:NSDictionary.class] || ![parsed[@"activity"] isKindOfClass:NSString.class] ||
                ![parsed[@"subject"] isKindOfClass:NSString.class] || ![parsed[@"cue"] isKindOfClass:NSString.class]) {
                fprintf(stderr, "%s invalid result: %s\n", names[i].UTF8String, result.UTF8String);
                return 5;
            }
            [samples addObject:@{@"fixture": names[i], @"seconds": @(seconds), @"tokens": sampledTokens,
                                 @"raw": result, @"parsed": parsed}];
        }
        NSData *output = [NSJSONSerialization dataWithJSONObject:@{@"load_seconds": @(loadSeconds), @"samples": samples}
                                                        options:NSJSONWritingSortedKeys error:&error];
        if (!output) return 6;
        printf("%s\n", [[NSString alloc] initWithData:output encoding:NSUTF8StringEncoding].UTF8String);
    }
    return 0;
}
