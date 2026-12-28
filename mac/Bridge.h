#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
typedef void (*WakeUI)(void);
typedef void (*Upload)(void *, const uint8_t *, uint32_t,uint32_t,uint32_t,uint32_t,uint32_t,uint32_t);
typedef int (*ReadInvitation)(void *,const char *,size_t);
int vk_invitation(const char *xml,const char *password,void *ctx,ReadInvitation readTicket);
int vc_check_keychain(const char *directory,int silent);
char *vc_vpn_probe(const char *id);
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
bool vc_ssh_input(const void *core,uint64_t id,const uint8_t *bytes,size_t len);
void vc_ssh_resize(const void *core,uint64_t id,uint32_t cols,uint32_t rows);
uint8_t *vc_ssh_output(const void *core,uint64_t id,size_t *len);
void vc_ssh_free(uint8_t *data,size_t len);

enum { WV_RA_CONNECTING=0, WV_RA_WAITING=1, WV_RA_WATCHING=2, WV_RA_FAILED=-1,
       WV_RA_KEY=-2, WV_RA_DENIED=-3, WV_RA_EXPIRED=-4, WV_RA_CLOSED=-5, WV_RA_PASSWORD=-6 };
typedef int (*ViewFrame)(void *,const uint8_t *,uint32_t,uint32_t,uint32_t);
void vk_init(void);
void *vk_view_new(const char *,uint16_t,int64_t,const char *,const char *,const char *,const char *,int64_t);
int vk_view_step(void *,void *,ViewFrame);
int vk_view_state(void *);
uint32_t vk_view_result(void *);
void vk_view_cancel(void *);
void vk_view_free(void *);

// Low byte is the control state. The complete value identifies this grant.
enum { WV_RC_VIEW=0, WV_RC_QUEUED=1, WV_RC_PENDING=2, WV_RC_ACTIVE=3,
       WV_RC_REFUSED=4, WV_RC_REVOKED=5, WV_RC_ENDING=6, WV_RC_TIMEOUT=7, WV_RC_UNAVAILABLE=8 };
uint64_t vk_view_control(void *);
bool vk_view_request(void *,uint64_t);
void vk_view_end(void *);
bool vk_view_input(void *,uint64_t,uint32_t kind,uint32_t code,uint32_t x,uint32_t y);

// MCP stdio process and the local, opt-in GUI broker. No Core pointer is
// available to the stdio process. A request owns its socket until reply.
int vc_mcp_stdio(void);
int vc_mcp_open(void);
void vc_mcp_close(int listener);
int vc_mcp_accept(int listener);
char *vc_mcp_read(int peer);
bool vc_mcp_pending(int peer);
void vc_mcp_reply(int peer, const char *response);
bool vc_mcp_frame(const void *core,uint64_t id,void *target,Upload copy,uint32_t *width,uint32_t *height);
