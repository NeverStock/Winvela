// Both the stdio process and the GUI run the very same executable. Bind a
// connection to the kernel audit token and the running binary's code hash.
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

bool wv_mcp_same_binary(int fd) {
    @autoreleasepool {
        uid_t uid;
        gid_t gid;
        audit_token_t token = {0};
        socklen_t n = sizeof(token);
        if (getpeereid(fd, &uid, &gid) || uid != geteuid() ||
            getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &n) || n != sizeof(token))
            return false;
        SecCodeRef me = NULL, peer = NULL;
        NSDictionary *attrs = @{(__bridge NSString *)kSecGuestAttributeAudit:
            [NSData dataWithBytes:&token length:sizeof(token)]};
        if (SecCodeCopyGuestWithAttributes(NULL, (__bridge CFDictionaryRef)attrs, 0, &peer))
            return false;
        CFDictionaryRef a = NULL, b = NULL;
        bool ok = !SecCodeCopySelf(0, &me) && !SecCodeCheckValidity(peer, 0, NULL) &&
                  !SecCodeCopySigningInformation(me, kSecCSSigningInformation, &a) &&
                  !SecCodeCopySigningInformation(peer, kSecCSSigningInformation, &b);
        if (ok) {
            CFTypeRef mine = CFDictionaryGetValue(a, kSecCodeInfoUnique);
            CFTypeRef theirs = CFDictionaryGetValue(b, kSecCodeInfoUnique);
            ok = mine && theirs && CFEqual(mine, theirs);
        }
        if (a) CFRelease(a);
        if (b) CFRelease(b);
        if (me) CFRelease(me);
        CFRelease(peer);
        return ok;
    }
}

bool wv_mcp_user_dir(char *path, size_t size) {
    size_t n = confstr(_CS_DARWIN_USER_TEMP_DIR, path, size);
    return n > 1 && n <= size;
}
