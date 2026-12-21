#import <Foundation/Foundation.h>
#import <Security/Security.h>

// The DER here is the leaf that FreeRDP parsed from the TLS connection.
// Never silently reuse an exception outside its validity interval.
int vk_certificate_current(const unsigned char *der, size_t length) {
    @autoreleasepool {
        NSData *data=[NSData dataWithBytesNoCopy:(void *)der length:length freeWhenDone:NO];
        SecCertificateRef cert=SecCertificateCreateWithData(NULL,(__bridge CFDataRef)data);
        if (!cert) return 0;
        NSDate *start=nil, *end=nil;
        if (@available(macOS 15, *)) {
            start=CFBridgingRelease(SecCertificateCopyNotValidBeforeDate(cert));
            end=CFBridgingRelease(SecCertificateCopyNotValidAfterDate(cert));
        } else {
            id before=(__bridge id)kSecOIDX509V1ValidityNotBefore;
            id after=(__bridge id)kSecOIDX509V1ValidityNotAfter;
            id key=(__bridge id)kSecPropertyKeyValue;
            NSDictionary *values=CFBridgingRelease(SecCertificateCopyValues(cert,(__bridge CFArrayRef)@[before,after],NULL));
            NSNumber *lo=values[before][key], *hi=values[after][key];
            if ([lo isKindOfClass:NSNumber.class] && [hi isKindOfClass:NSNumber.class]) {
                start=[NSDate dateWithTimeIntervalSinceReferenceDate:lo.doubleValue];
                end=[NSDate dateWithTimeIntervalSinceReferenceDate:hi.doubleValue];
            }
        }
        CFRelease(cert);
        NSDate *now=NSDate.date;
        return start && end && [now compare:start]!=NSOrderedAscending && [now compare:end]==NSOrderedAscending;
    }
}
