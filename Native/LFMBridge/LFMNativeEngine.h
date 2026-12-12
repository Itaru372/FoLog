#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface LFMNativeEngine : NSObject
- (BOOL)loadModel:(NSString *)model projector:(NSString *)projector error:(NSError **)error;
// Without the GPU the model runs on the CPU alone, which is what the system allows in the background.
- (BOOL)loadModel:(NSString *)model projector:(NSString *)projector useGPU:(BOOL)useGPU error:(NSError **)error;
- (void)unload;
// The place of the image inside a prompt passed to `generate`.
+ (NSString *)imageMarker;
// Runs a complete prompt under a grammar that describes one flat JSON object. `rgb` may be nil for text only.
- (nullable NSString *)generate:(NSString *)prompt rgb:(nullable NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height grammar:(NSString *)grammar maxTokens:(NSInteger)maxTokens error:(NSError **)error;
- (nullable NSString *)classifyRGB:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height error:(NSError **)error;
- (nullable NSString *)classifyScreenRGB:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height error:(NSError **)error;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
