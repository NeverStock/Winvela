#pragma once
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#include <xpc/xpc.h>

#define WV_CLIENT_ID "local.winvela.rdp"
#define WV_ACCESS_ID WV_CLIENT_ID ".access"
#define WV_LIMIT 8192
enum WVOperation { WVHello=1, WVLogin, WVPassword, WVSave, WVForget };

// Both ends pin the other identifier AND the certificate signing this process.
// macOS requirement language uses the SHA-1 fingerprint for a certificate leaf.
// No certificate names, paths, PIDs or client-supplied identities are trusted.
static inline bool WVAuthenticate(xpc_connection_t peer, const char *identifier) {
    SecCodeRef selfCode=NULL;
    CFDictionaryRef raw=NULL;
    if (SecCodeCopySelf(kSecCSDefaultFlags,&selfCode)!=errSecSuccess) return false;
    OSStatus result=SecCodeCopySigningInformation(selfCode,kSecCSSigningInformation,&raw);
    CFRelease(selfCode);
    if (result!=errSecSuccess || !raw) return false;
    NSDictionary *info=CFBridgingRelease(raw);
    NSArray *certs=info[(__bridge NSString *)kSecCodeInfoCertificates];
    if (![certs isKindOfClass:NSArray.class] || !certs.count) return false;
    NSData *der=CFBridgingRelease(SecCertificateCopyData((__bridge SecCertificateRef)certs.firstObject));
    if (!der.length || der.length>UINT32_MAX) return false;
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(der.bytes,(CC_LONG)der.length,digest);
    NSMutableString *rule=[NSMutableString stringWithFormat:@"identifier \"%s\" and certificate leaf = H\"",identifier];
    for (size_t i=0;i<sizeof(digest);i++) [rule appendFormat:@"%02x",digest[i]];
    [rule appendString:@"\""];
    return xpc_connection_set_peer_code_signing_requirement(peer,rule.UTF8String)==0;
}
