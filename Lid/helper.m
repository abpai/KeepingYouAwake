#import "Lease.h"
#import <IOKit/IOKitLib.h>

#define SERVICE "com.abpai.KeepingYouAwake.lid"

static int sleepDisabled(void)
{
    io_service_t root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    if(!root) { return -1; }
    id flag = CFBridgingRelease(IORegistryEntryCreateCFProperty(root, CFSTR("SleepDisabled"), NULL, 0));
    IOObjectRelease(root);
    return [flag isKindOfClass:NSNumber.class] ? [flag intValue] : -1;
}

static BOOL setDisabled(BOOL disabled)
{
    // No client-controlled arguments. A successful exit alone is not a readback.
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/pmset"];
    task.arguments = @[@"-a", @"disablesleep", disabled ? @"1" : @"0"];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    task.terminationHandler = ^(__unused NSTask *process) { dispatch_semaphore_signal(done); };
    if(![task launchAndReturnError:nil]) { return NO; }
    if(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)))
    {
        if(task.running) { [task terminate]; }
        // Keep the recovery marker until launchd restarts us and verifies the result.
        exit(EX_TEMPFAIL);
    }
    for(int i = 0; i < 20 && sleepDisabled() != disabled; ++i) { usleep(100000); }
    return task.terminationStatus == 0 && sleepDisabled() == disabled;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool
    {
        if(geteuid() != 0 || argc != 3) { return EX_USAGE; }
        marker = "/var/db/" SERVICE ".active";
        restore();
        uid_t uid = (uid_t)strtoul(argv[2], NULL, 10);
        if(!uid || strlen(argv[1]) != 40 || strspn(argv[1], "0123456789abcdef") != 40) { return EX_USAGE; }
        NSString *requirement = [NSString stringWithFormat:@"cdhash H\"%s\"", argv[1]];
        dispatch_queue_t queue = dispatch_get_main_queue();
        static xpc_connection_t listener;
        listener = xpc_connection_create_mach_service(SERVICE, queue, XPC_CONNECTION_MACH_SERVICE_LISTENER);
        if(!listener || xpc_connection_set_peer_code_signing_requirement(listener, requirement.UTF8String)) { return EX_CONFIG; }
        xpc_connection_set_event_handler(listener, ^(xpc_object_t peer) {
            if(xpc_get_type(peer) != XPC_TYPE_CONNECTION) { exit(EX_UNAVAILABLE); }
            xpc_connection_set_target_queue(peer, queue);
            xpc_connection_set_event_handler(peer, ^(xpc_object_t message) {
                if(xpc_get_type(message) == XPC_TYPE_DICTIONARY && xpc_connection_get_euid(peer) != uid)
                {
                    xpc_connection_cancel(peer);
                    return;
                }
                handle(peer, message);
            });
            xpc_connection_activate(peer);
        });
        signal(SIGTERM, SIG_IGN);
        static dispatch_source_t stop;
        stop = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, queue);
        dispatch_source_set_event_handler(stop, ^{ restore(); exit(0); });
        dispatch_activate(stop);
        xpc_connection_activate(listener);
        dispatch_main();
    }
}
