#import "Protocol.h"
#include <unistd.h>
#include <sys/resource.h>

// No caller-supplied service, query, label or file path. One opaque account per request.
static NSString *const service=@"local.winvela.rdp.credentials.v1";
static OSStatus perform(xpc_object_t request, xpc_object_t reply) {
    uint64_t operation=xpc_dictionary_get_uint64(request,"op");
    if (operation==WVHello) return errSecSuccess;
    const char *key=xpc_dictionary_get_string(request,"account");
    if (!key || strlen(key)!=64 || strspn(key,"0123456789abcdef")!=64) return errSecParam;
    NSMutableDictionary *item=[@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                                  (__bridge id)kSecAttrService:service,
                                  (__bridge id)kSecAttrAccount:[NSString stringWithUTF8String:key]} mutableCopy];
    if (operation==WVForget) return SecItemDelete((__bridge CFDictionaryRef)item);
    if (operation==WVSave) {
        size_t length=0;
        const uint8_t *bytes=xpc_dictionary_get_data(request,"pair",&length);
        uint64_t login=xpc_dictionary_get_uint64(request,"length");
        if (!bytes || length<3 || length>WV_LIMIT || !login || login>=length-1 ||
            bytes[login] || memchr(bytes,0,login) || memchr(bytes+login+1,0,length-login-1))
            return errSecParam;
        item[(__bridge id)kSecAttrLabel]=[NSString stringWithFormat:@"Winvela (%.8s)",key];
        item[(__bridge id)kSecAttrGeneric]=[NSData dataWithBytes:bytes length:login];
        item[(__bridge id)kSecValueData]=[NSData dataWithBytesNoCopy:(void *)bytes length:length freeWhenDone:NO];
        return SecItemAdd((__bridge CFDictionaryRef)item,NULL);
    }
    if (operation!=WVLogin && operation!=WVPassword) return errSecParam;
    BOOL loginOnly=operation==WVLogin;
    item[(__bridge id)(loginOnly?kSecReturnAttributes:kSecReturnData)]=@YES;
    item[(__bridge id)kSecMatchLimit]=(__bridge id)kSecMatchLimitOne;
    CFTypeRef ref=NULL;
    OSStatus status=SecItemCopyMatching((__bridge CFDictionaryRef)item,&ref);
    if (status!=errSecSuccess) return status;
    id result=CFBridgingRelease(ref);
    if (loginOnly && ![result isKindOfClass:NSDictionary.class]) return errSecDecode;
    NSData *bytes=loginOnly ? result[(__bridge id)kSecAttrGeneric] : result;
    if (![bytes isKindOfClass:NSData.class] || !bytes.length || bytes.length>WV_LIMIT) return errSecDecode;
    xpc_dictionary_set_data(reply,"value",bytes.bytes,bytes.length);
    return errSecSuccess;
}

// Serialize calls to the login keychain. A silent verification must never
// display a dialog or change the interaction policy of a concurrent operation.
static OSStatus dispatchRequest(xpc_object_t request, xpc_object_t reply) {
    if (!xpc_dictionary_get_bool(request,"silent")) return perform(request,reply);
    uint64_t op=xpc_dictionary_get_uint64(request,"op");
    if (op!=WVPassword && op!=WVLogin) return errSecParam;
    Boolean wasAllowed=false;
    if (SecKeychainGetUserInteractionAllowed(&wasAllowed) || SecKeychainSetUserInteractionAllowed(false))
        return errSecInteractionNotAllowed;
    OSStatus status=perform(request,reply);
    if (SecKeychainSetUserInteractionAllowed(wasAllowed)) _exit(1);
    return status;
}

static dispatch_queue_t queue;
static void acceptClient(xpc_connection_t peer) {
    @autoreleasepool {
        if (!WVAuthenticate(peer,WV_CLIENT_ID)) {xpc_connection_cancel(peer);return;}
        xpc_connection_set_target_queue(peer,queue);
        xpc_connection_set_event_handler(peer,^(xpc_object_t message) {
            @autoreleasepool {
                if (xpc_get_type(message)!=XPC_TYPE_DICTIONARY) return;
                xpc_object_t reply=xpc_dictionary_create_reply(message);
                if (!reply) return;
                xpc_dictionary_set_int64(reply,"status",dispatchRequest(message,reply));
                xpc_connection_send_message(xpc_dictionary_get_remote_connection(message),reply);
            }
        });
        xpc_connection_activate(peer);
    }
}

int main(void) {
    struct rlimit none={0,0};
    setrlimit(RLIMIT_CORE,&none);
    queue=dispatch_queue_create("local.winvela.keychain",DISPATCH_QUEUE_SERIAL);
    xpc_main(acceptClient);
}
