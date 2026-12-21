// One signed client holds one connection. All state changes run on the main queue.
#import <Foundation/Foundation.h>
#import <xpc/xpc.h>
#import <fcntl.h>
#import <sysexits.h>

// Only these operations depend on system power management.
static int sleepDisabled(void);
static BOOL setDisabled(BOOL disabled);
static const char *marker;
static xpc_connection_t owner;
static dispatch_source_t expiry;

static void restore(void)
{
    if(expiry) { dispatch_source_cancel(expiry); }
    expiry = nil;
    if(owner) { xpc_connection_cancel(owner); }
    owner = nil;

    // A failed reset keeps the marker. launchd retries recovery on abnormal exit.
    if(access(marker, F_OK) != 0 && errno == ENOENT) { return; }
    if((sleepDisabled() != 0 && !setDisabled(NO)) || unlink(marker) != 0)
    {
        NSLog(@"Could not restore normal sleep. Retrying via launchd.");
        exit(EX_TEMPFAIL);
    }
}

static BOOL acquire(xpc_connection_t peer)
{
    if(owner || sleepDisabled() != 0) { return NO; }
    int fd = open(marker, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if(fd < 0) { return NO; }
    BOOL saved = fsync(fd) == 0;
    close(fd);
    if(!saved || !setDisabled(YES))
    {
        restore();
        return NO;
    }
    owner = peer;
    expiry = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(expiry, ^{ restore(); });
    dispatch_activate(expiry);
    return YES;
}

static void handle(xpc_connection_t peer, xpc_object_t message)
{
    if(xpc_get_type(message) != XPC_TYPE_DICTIONARY)
    {
        if(peer == owner) { restore(); }
        return;
    }
    xpc_object_t reply = xpc_dictionary_create_reply(message);
    if(!reply) { return; }
    BOOL start = xpc_dictionary_get_bool(message, "start");
    BOOL ok = start ? acquire(peer) : (peer == owner && sleepDisabled() == 1);
    if(ok)
    {
        // A renewal only moves the deadline. Never reassert over another tool.
        dispatch_source_set_timer(expiry, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), DISPATCH_TIME_FOREVER, 0);
    }
    xpc_dictionary_set_bool(reply, "ok", ok);
    xpc_connection_send_message(peer, reply);
    if(!ok && peer == owner) { restore(); }
}
