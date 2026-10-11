#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface LFMNativeEngine : NSObject
- (BOOL)loadModel:(NSString *)model projector:(NSString *)projector error:(NSError **)error;
- (nullable NSString *)classifyRGB:(NSData *)rgb width:(NSUInteger)width height:(NSUInteger)height error:(NSError **)error;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
