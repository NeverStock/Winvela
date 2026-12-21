#import <AVFoundation/AVFoundation.h>

// AppKit owns all consent prompts. Recheck before constructing the real device.
int vk_mic_allowed(void) {
    @autoreleasepool {
        return [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]
               == AVAuthorizationStatusAuthorized;
    }
}
