#import "KYALidSession.h"
#import <KYAApplicationSupport/KYAApplicationSupport.h>
#import <KYADeviceInfo/KYADeviceInfo.h>
#import <xpc/xpc.h>

@implementation KYALidSession
{
    xpc_connection_t _connection;
    dispatch_source_t _heartbeat;
    dispatch_block_t _ready;
    void (^_failure)(NSString *);
    BOOL _waiting;
}

- (void)dealloc
{
    if(_heartbeat) { dispatch_source_cancel(_heartbeat); }
    if(_connection) { xpc_connection_cancel(_connection); }
}

- (void)startWhenReady:(dispatch_block_t)ready failure:(void (^)(NSString *))failure
{
    _ready = [ready copy];
    _failure = [failure copy];
    dispatch_queue_t main = dispatch_get_main_queue();
    _connection = xpc_connection_create_mach_service("com.abpai.KeepingYouAwake.lid", main,
                                                     XPC_CONNECTION_MACH_SERVICE_PRIVILEGED);
    if(!_connection) { [self helperUnavailable]; return; }
    __weak typeof(self) weakSelf = self;
    xpc_connection_set_event_handler(_connection, ^(xpc_object_t event) {
        [weakSelf helperUnavailable];
    });
    xpc_connection_activate(_connection);

    // Run on the UI queue so a hung app also stops renewing the helper's timeout.
    _heartbeat = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, main);
    dispatch_source_set_timer(_heartbeat, DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC, NSEC_PER_SEC);
    dispatch_source_set_event_handler(_heartbeat, ^{ [weakSelf renew]; });
    dispatch_activate(_heartbeat);
}

- (void)helperUnavailable
{
    _failure(NSLocalizedString(@"Run Install.command from this build, then try again. You can also turn off Keep Awake With Lid Closed in Advanced settings.", nil));
}

- (void)renew
{
    if(_waiting) { [self helperUnavailable]; return; }
    if(NSProcessInfo.processInfo.thermalState == NSProcessInfoThermalStateCritical)
    {
        _failure(NSLocalizedString(@"Your Mac is too hot to keep awake with the lid closed.", nil));
        return;
    }
    KYABatteryMonitor *battery = KYADevice.currentDevice.batteryMonitor;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    CGFloat floor = defaults.kya_isBatteryCapacityThresholdEnabled ? defaults.kya_batteryCapacityThreshold : 10;
    CGFloat charge = battery.currentCapacity;
    if(charge < 0 || (charge <= floor && battery.state != KYADeviceBatteryStateCharging))
    {
        _failure(NSLocalizedString(@"Battery charge is low or unavailable. Connect power and try again.", nil));
        return;
    }

    _waiting = YES;
    xpc_object_t request = xpc_dictionary_create_empty();
    xpc_dictionary_set_bool(request, "start", _ready != nil);
    __weak typeof(self) weakSelf = self;
    xpc_connection_send_message_with_reply(_connection, request, dispatch_get_main_queue(), ^(xpc_object_t reply) {
        [weakSelf handleReply:reply];
    });
}

- (void)handleReply:(xpc_object_t)reply
{
    _waiting = NO;
    if(xpc_get_type(reply) != XPC_TYPE_DICTIONARY) { [self helperUnavailable]; return; }
    if(!xpc_dictionary_get_bool(reply, "ok"))
    {
        _failure(NSLocalizedString(@"Could not verify the Mac’s sleep setting. Stop other closed-lid utilities and try again.", nil));
        return;
    }
    if(_ready)
    {
        dispatch_block_t ready = _ready;
        _ready = nil;
        ready();
    }
}

@end
