#include <stdint.h>
typedef void (*WakeUI)(void);
typedef void (*Upload)(void *, const uint8_t *, uint32_t,uint32_t,uint32_t,uint32_t,uint32_t,uint32_t);
int vc_check_keychain(const char *directory,int silent);
void *vc_open(const char *directory,WakeUI wake);
void vc_close(void *core);
char *vc_request(void *core,const char *json,const char *password);
char *vc_sources(const char *paths);
void vc_release(char *data);
void vc_input(void *core,uint64_t id,uint32_t kind,uint32_t code,uint32_t x,uint32_t y);
void vc_text(void *core,uint64_t id,const char *text);
void vc_upload(void *core,uint64_t id,int full,void *target,Upload callback);
typedef void (*ReceiveClipboard)(void *,uint32_t,const uint8_t *,uint32_t);
// -1 rejected, 0 no channel, 1 no local offer, 2 awaiting ACK, 3 accepted.
int vc_clipboard_status(const void *core,uint64_t id);
void vc_clipboard_begin_copy(const void *core,uint64_t id);
// mode: 0 deselect, 1 foreground, 2 after Copy, 3 finish an existing file transfer only.
int vc_clipboard(void *core,uint64_t id,int mode,void *target,ReceiveClipboard copy);
void vc_publish(void *core,uint64_t id,uint32_t format,const uint8_t *data,uint32_t length);
typedef struct { uint64_t done, total, speed; } FileProgress;
// 0 idle, 1 receiving, 102 preparing selection, 103 sending. Negative values report an error.
int vc_file_status(const void *core,uint64_t id,FileProgress *progress);
