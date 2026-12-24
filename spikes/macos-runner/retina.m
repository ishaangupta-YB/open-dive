// CI-only: can a 2x display be created on a headless runner? Uses private CoreGraphics
// classes, so this must never ship in the app.
#import <AppKit/AppKit.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue; @property(retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned int hiDPI; @property(retain) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly) CGDirectDisplayID displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@end
int main(void) { @autoreleasepool {
  [NSApplication sharedApplication];
  CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
  d.queue = dispatch_get_main_queue(); d.name = @"ci-retina"; d.maxPixelsWide = 2560; d.maxPixelsHigh = 1600;
  d.sizeInMillimeters = CGSizeMake(300, 190); d.productID = 0x1234; d.vendorID = 0x3456; d.serialNum = 1;
  CGVirtualDisplay *v = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
  CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new]; s.hiDPI = 1;
  s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1280 height:800 refreshRate:60]];
  BOOL ok = [v applySettings:s];
  [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:3]];
  CGDisplayModeRef m = CGDisplayCopyDisplayMode(v.displayID);
  double scale = m ? (double)CGDisplayModeGetPixelWidth(m) / CGDisplayModeGetWidth(m) : 0;
  CGRect b = CGDisplayBounds(v.displayID);
  printf("{\"check\":\"retina.virtual_display\",\"ok\":%s,\"scale\":%.1f,\"bounds\":\"%.0f,%.0f %.0fx%.0f\",\"screens\":%lu}\n", ok && scale == 2 ? "true" : "false", scale, b.origin.x, b.origin.y, b.size.width, b.size.height, (unsigned long)NSScreen.screens.count);
} return 0; }
