#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Creates and owns an off-screen macOS virtual display via the private
/// CoreGraphics CGVirtualDisplay API. The display lives as long as this object;
/// -stop (or dealloc) tears it down.
@interface VirtualDisplay : NSObject

/// CGDirectDisplayID of the live virtual display, or 0 if not started.
@property (nonatomic, readonly) uint32_t displayID;

/// Actual served size (= what macVNC/ScreenCaptureKit see), for logging.
@property (nonatomic, readonly) uint32_t servedWidth;
@property (nonatomic, readonly) uint32_t servedHeight;

/// Create the virtual display at exactly width x height pixels.
/// Returns NO and sets *error on failure.
- (BOOL)startWithWidth:(uint32_t)width
                height:(uint32_t)height
                 error:(NSString *_Nullable *_Nullable)error;

- (void)stop;

@end

NS_ASSUME_NONNULL_END
