#import <Foundation/Foundation.h>

/// Keep this object alive only while a manually requested session is pending or active.
@interface KYALidSession : NSObject
- (void)startWhenReady:(dispatch_block_t)ready failure:(void (^)(NSString *reason))failure;
@end
