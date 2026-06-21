#import "VirtualDisplay.h"
#import <CoreGraphics/CoreGraphics.h>

// --- Private CoreGraphics CGVirtualDisplay API ----------------------------
// These classes live in CoreGraphics but aren't in the public headers; we
// redeclare just what we use. Same API BetterDisplay & friends rely on.

@class CGVirtualDisplay;

@interface CGVirtualDisplayDescriptor : NSObject
@property(retain, nonatomic) dispatch_queue_t queue;
@property(nonatomic) unsigned int vendorID;
@property(nonatomic) unsigned int productID;
@property(nonatomic) unsigned int serialNum;
@property(copy, nonatomic) NSString *name;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) unsigned int maxPixelsWide;
@property(nonatomic) unsigned int maxPixelsHigh;
@property(nonatomic) CGPoint redPrimary;
@property(nonatomic) CGPoint greenPrimary;
@property(nonatomic) CGPoint bluePrimary;
@property(nonatomic) CGPoint whitePoint;
@property(copy, nonatomic) void (^terminationHandler)(id, CGVirtualDisplay *);
@end

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width
                       height:(unsigned int)height
                  refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(retain, nonatomic) NSArray *modes;
@property(nonatomic) unsigned int hiDPI;
@property(nonatomic) unsigned int rotation;
@end

@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property(readonly, nonatomic) unsigned int displayID;
@end

// --------------------------------------------------------------------------

@implementation VirtualDisplay {
    CGVirtualDisplay *_display;   // strong: owns the live display
    dispatch_queue_t _queue;
}

@synthesize displayID = _displayID;

- (BOOL)startWithWidth:(uint32_t)width
                height:(uint32_t)height
                 error:(NSString *_Nullable *_Nullable)error {
    Class DescCls     = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class SettingsCls = NSClassFromString(@"CGVirtualDisplaySettings");
    Class ModeCls     = NSClassFromString(@"CGVirtualDisplayMode");
    Class DisplayCls  = NSClassFromString(@"CGVirtualDisplay");
    if (!DescCls || !SettingsCls || !ModeCls || !DisplayCls) {
        if (error) *error = @"CGVirtualDisplay private API unavailable on this macOS build.";
        return NO;
    }

    _queue = dispatch_queue_create("nz.watchful.virtualdisplay", DISPATCH_QUEUE_SERIAL);

    CGVirtualDisplayDescriptor *desc = [[DescCls alloc] init];
    desc.queue = _queue;
    desc.name = @"Watchful Virtual Display";
    desc.vendorID = 0x1234;
    desc.productID = 0x1620;
    desc.serialNum = arc4random();   // unique per instance - avoids EDID collisions
    desc.sizeInMillimeters = CGSizeMake(310, 230); // only affects reported DPI
    desc.maxPixelsWide = width;
    desc.maxPixelsHigh = height;
    desc.redPrimary   = CGPointMake(0.640, 0.330);
    desc.greenPrimary = CGPointMake(0.300, 0.600);
    desc.bluePrimary  = CGPointMake(0.150, 0.060);
    desc.whitePoint   = CGPointMake(0.3127, 0.3290);

    CGVirtualDisplay *display = [[DisplayCls alloc] initWithDescriptor:desc];
    if (!display) {
        if (error) *error = @"Failed to create CGVirtualDisplay.";
        return NO;
    }

    CGVirtualDisplayMode *mode =
        [[ModeCls alloc] initWithWidth:width height:height refreshRate:60.0];
    CGVirtualDisplaySettings *settings = [[SettingsCls alloc] init];
    settings.modes = @[mode];
    settings.hiDPI = 0;     // 1px == 1pt, so the framebuffer is exactly WxH
    settings.rotation = 0;

    if (![display applySettings:settings]) {
        if (error) *error = @"applySettings failed.";
        return NO;
    }

    _display = display;
    _displayID = 0;

    // The displayID, the mode catalog, and the display coming online all land
    // ASYNCHRONOUSLY after applySettings - and at different times in a GUI app vs
    // a CLI process. So poll: re-read the id until it's assigned, then force our
    // exact WxH (1x) mode and verify the served size actually became WxH before
    // returning. Served size = CGDisplayPixelsWide (points); for a 1x mode that
    // equals the pixel width, which is what both macVNC and ScreenCaptureKit use.
    // NOTE: callers must run this off the main thread (the poll blocks).
    BOOL ok = NO;
    for (int attempt = 0; attempt < 60 && !ok; attempt++) {
        usleep(150000); // 150ms

        if (_displayID == 0) _displayID = display.displayID;
        if (_displayID == 0) continue;  // not assigned yet

        CFArrayRef modes = CGDisplayCopyAllDisplayModes(_displayID, NULL);
        CGDisplayModeRef target = NULL;
        if (modes) {
            for (CFIndex i = 0; i < CFArrayGetCount(modes); i++) {
                CGDisplayModeRef mm = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
                if (CGDisplayModeGetPixelWidth(mm) == width &&
                    CGDisplayModeGetPixelHeight(mm) == height) { target = mm; break; }
            }
            if (target) {
                CGDisplayConfigRef cfg;
                if (CGBeginDisplayConfiguration(&cfg) == kCGErrorSuccess) {
                    CGConfigureDisplayWithDisplayMode(cfg, _displayID, target, NULL);
                    CGCompleteDisplayConfiguration(cfg, kCGConfigurePermanently);
                }
            }
            CFRelease(modes);
        }

        ok = (CGDisplayPixelsWide(_displayID) == width &&
              CGDisplayPixelsHigh(_displayID) == height);
    }

    if (!ok && error) {
        *error = [NSString stringWithFormat:@"display settled at %zux%zu, not %ux%u",
                  CGDisplayPixelsWide(_displayID), CGDisplayPixelsHigh(_displayID), width, height];
        return NO;
    }
    return YES;
}

- (uint32_t)servedWidth  { return _displayID ? (uint32_t)CGDisplayPixelsWide(_displayID) : 0; }
- (uint32_t)servedHeight { return _displayID ? (uint32_t)CGDisplayPixelsHigh(_displayID) : 0; }

- (void)stop {
    _display = nil;   // releasing the owner tears down the virtual display
    _displayID = 0;
    _queue = nil;
}

- (void)dealloc {
    [self stop];
}

@end
