#import "keychain/Protocol.h"

// The app never falls back to direct access. A new, authenticated connection
// for each transaction also works after XPC idle termination or an update.
static OSStatus statusOf(xpc_object_t reply) {
    if (!reply || xpc_get_type(reply)!=XPC_TYPE_DICTIONARY) return errSecNotAvailable;
    xpc_object_t code=xpc_dictionary_get_value(reply,"status");
    if (!code || xpc_get_type(code)!=XPC_TYPE_INT64) return errSecDecode;
    return (OSStatus)xpc_int64_get_value(code);
}
static OSStatus call(xpc_object_t request, uint8_t *value, size_t capacity, size_t *len) {
    xpc_connection_t peer=xpc_connection_create(WV_ACCESS_ID,NULL);
    if (!peer) return errSecNotAvailable;
    if (!WVAuthenticate(peer,WV_ACCESS_ID)) {
        xpc_connection_cancel(peer);
        return errSecNotAvailable;
    }
    xpc_connection_set_event_handler(peer,^(xpc_object_t event){(void)event;});
    xpc_connection_activate(peer);
    // Require a signed reply before even sending the account ID or a new password.
    xpc_object_t hello=xpc_dictionary_create_empty();
    xpc_dictionary_set_uint64(hello,"op",WVHello);
    OSStatus status=statusOf(xpc_connection_send_message_with_reply_sync(peer,hello));
    if (status==errSecSuccess) {
        xpc_object_t reply=xpc_connection_send_message_with_reply_sync(peer,request);
        status=statusOf(reply);
        if (status==errSecSuccess && value) {
            size_t size=0;
            const void *bytes=xpc_dictionary_get_data(reply,"value",&size);
            if (!bytes || !size || size>capacity) status=errSecDecode;
            else {memcpy(value,bytes,size);*len=size;}
        }
    }
    xpc_connection_cancel(peer);
    return status;
}
static xpc_object_t message(const char *refKey, enum WVOperation op) {
    xpc_object_t request=xpc_dictionary_create_empty();
    xpc_dictionary_set_uint64(request,"op",op);
    xpc_dictionary_set_string(request,"account",refKey);
    return request;
}
int vk_store(const char *refKey, const unsigned char *value, size_t length, size_t loginLength) {
    @autoreleasepool {
        if (!loginLength || loginLength>=length || length>WV_LIMIT) return errSecParam;
        xpc_object_t request=message(refKey,WVSave);
        xpc_dictionary_set_data(request,"pair",value,length);
        xpc_dictionary_set_uint64(request,"length",loginLength);
        return call(request,NULL,0,NULL);
    }
}
int vk_load(const char *refKey, unsigned char *value, size_t capacity, size_t *len, int loginOnly, int silent) {
    @autoreleasepool {
        xpc_object_t request=message(refKey,loginOnly?WVLogin:WVPassword);
        xpc_dictionary_set_bool(request,"silent",silent!=0);
        return call(request,value,capacity,len);
    }
}
int vk_forget(const char *refKey) {
    @autoreleasepool {return call(message(refKey,WVForget),NULL,0,NULL);}
}
