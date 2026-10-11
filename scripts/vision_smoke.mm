#import <AppKit/AppKit.h>
#import "LFMNativeEngine.h"
#include <vector>
int main(int argc, char **argv) {
 @autoreleasepool {
  if (argc != 3) return 2;
  const int side = 768;
  NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil pixelsWide:side pixelsHigh:side bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:side*4 bitsPerPixel:32];
  NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
  [NSGraphicsContext saveGraphicsState]; [NSGraphicsContext setCurrentContext:context];
  [[NSColor colorWithWhite:0.6 alpha:1] setFill]; NSRectFill(NSMakeRect(0,0,side,side));
  [[NSColor whiteColor] setFill]; NSRectFill(NSMakeRect(60,30,640,700));
  NSDictionary *style = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:28], NSForegroundColorAttributeName: NSColor.blackColor};
  [@"MATHEMATICS\n\nAlgebra practice\n\nSolve: 2x + 5 = 17\n\nx = 6\n\n3x - 4 = 11\n\nx = 5\n\nGeometry: Area = length x width" drawInRect:NSMakeRect(100,50,590,610) withAttributes:style];
  [NSGraphicsContext restoreGraphicsState];
  NSMutableData *rgb = [NSMutableData dataWithLength:side*side*3]; unsigned char *out=(unsigned char *)rgb.mutableBytes;
  for (int i=0;i<side*side;i++) { out[i*3]=bitmap.bitmapData[i*4]; out[i*3+1]=bitmap.bitmapData[i*4+1]; out[i*3+2]=bitmap.bitmapData[i*4+2]; }
  LFMNativeEngine *engine = [LFMNativeEngine new]; NSError *error = nil;
  if (![engine loadModel:@(argv[1]) projector:@(argv[2]) error:&error]) { fprintf(stderr,"load failed: %s\n",error.localizedDescription.UTF8String); return 3; }
  for (int i=0;i<2;i++) {
   auto start = [NSDate date];
   NSString *result = [engine classifyRGB:rgb width:side height:side error:&error];
   if (!result) { fprintf(stderr,"vision failed: %s\n",error.localizedDescription.UTF8String); return 4; }
   printf("pass=%d seconds=%.2f result=%s\n",i+1,-start.timeIntervalSinceNow,result.UTF8String);
  }
  memset(rgb.mutableBytes,0,rgb.length);
 }
 return 0;
}
