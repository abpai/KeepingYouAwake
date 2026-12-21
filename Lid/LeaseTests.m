// Exercise the real XPC handlers with a temporary marker and an in-memory power setting.
#import "Lease.h"
#import <assert.h>

static int disabled, writes;
static BOOL failWrite;
static int sleepDisabled(void) { return disabled; }
static BOOL setDisabled(BOOL value)
{
    writes++;
    if(failWrite) { return NO; }
    disabled = value;
    return YES;
}

static BOOL request(xpc_connection_t client, BOOL start)
{
    xpc_object_t message = xpc_dictionary_create_empty();
    xpc_dictionary_set_bool(message, "start", start);
    xpc_object_t reply = xpc_connection_send_message_with_reply_sync(client, message);
    assert(xpc_get_type(reply) == XPC_TYPE_DICTIONARY);
    return xpc_dictionary_get_bool(reply, "ok");
}

int main(int argc, char *argv[])
{
    assert(argc == 2 && geteuid() != 0);
    alarm(10);
    marker = argv[1];
    assert(access(marker, F_OK) != 0 && errno == ENOENT);
    static xpc_connection_t listener;
    listener = xpc_connection_create(NULL, dispatch_get_main_queue());
    xpc_connection_set_event_handler(listener, ^(xpc_object_t peer) {
        if(xpc_get_type(peer) != XPC_TYPE_CONNECTION) { return; }
        xpc_connection_set_target_queue(peer, dispatch_get_main_queue());
        xpc_connection_set_event_handler(peer, ^(xpc_object_t event) { handle(peer, event); });
        xpc_connection_activate(peer);
    });
    xpc_connection_activate(listener);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        xpc_connection_t client = xpc_connection_create_from_endpoint(xpc_endpoint_create(listener));
        xpc_connection_set_event_handler(client, ^(__unused xpc_object_t event) {});
        xpc_connection_activate(client);
        disabled = -1;
        assert(!request(client, YES));
        disabled = 1;
        assert(!request(client, YES) && writes == 0);
        disabled = 0;
        failWrite = YES;
        assert(!request(client, YES) && access(marker, F_OK) != 0);
        failWrite = NO;
        assert(!request(client, NO)); // A late renewal cannot start a session.
        assert(request(client, YES) && disabled && access(marker, F_OK) == 0);
        assert(request(client, NO) && writes == 2);
        xpc_connection_cancel(client);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            assert(!disabled && !owner && access(marker, F_OK) != 0);
            assert(acquire(listener));
            dispatch_source_set_timer(expiry, DISPATCH_TIME_NOW, DISPATCH_TIME_FOREVER, 0);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                assert(!disabled && !owner && access(marker, F_OK) != 0);
                assert(close(open(marker, O_CREAT | O_EXCL, 0600)) == 0);
                disabled = 1;
                restore();
                assert(!disabled && access(marker, F_OK) != 0);
                puts("Passed conflict, failure, renewal, disconnect, timeout and restart checks.");
                exit(0);
            });
        });
    });
    dispatch_main();
}
