// FreeRDP 3.35 ABI adapter. The owning Rust thread pumps events, handles UI and owns pixels.
#include <stdint.h>
#include <fcntl.h>
#include <freerdp/transport_io.h>
#include <math.h>
#include <stddef.h>
#include <string.h>
#include <freerdp/config.h>
#include <freerdp/crypto/certificate.h>
#include <freerdp/utils/helpers.h>
#include <freerdp/client.h>
#include <freerdp/client/cmdline.h>
#include <freerdp/freerdp.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/multitransport.h>
#include <freerdp/channels/drdynvc.h>
#include <freerdp/client/disp.h>
#include <freerdp/client/cliprdr.h>
#include <pthread.h>
#include <freerdp/autodetect.h>
#include <freerdp/input.h>
#include <freerdp/settings.h>
#include <winpr/synch.h>
#include <winpr/handle.h>
#include <winpr/wlog.h>
#ifndef WITH_RDPEUDP
#error "This client requires a FreeRDP build with WITH_RDPEUDP=ON"
#endif

typedef struct {
    rdpClientContext client;
    void* owner;
    int vpn_stream;
    HANDLE wake;
    pthread_mutex_t display_lock;
    DispClientContext* display;
    CliprdrClientContext* clipboard;
    uint64_t max_pixels;
    UINT32 scale;
    struct SessionAudio* audio;
} Session;
#include "audio.h"
#include "assistance.h"
#include "clipboard.h"

extern int vk_frame(void*,const BYTE*,int,int,int,int,int,int,int);
extern int vk_cert(void*,const char*,UINT16,const char*,const BYTE*,size_t,int,int);
extern int vk_certificate_current(const BYTE*,size_t);
static BOOL begin(rdpContext* c) {
    c->gdi->primary->hdc->hwnd->invalid->null = TRUE;
    return TRUE;
}
static BOOL end(rdpContext* c) {
    rdpGdi* g=c->gdi;
    const GDI_RGN* r=g->primary->hdc->hwnd->invalid;
    if(!r || r->null) return TRUE;
    return vk_frame(((Session*)c)->owner,g->primary_buffer,g->width,g->height,g->stride,r->x,r->y,r->w,r->h);
}
static BOOL resize(rdpContext* c) {
    UINT32 w=freerdp_settings_get_uint32(c->settings,FreeRDP_DesktopWidth);
    UINT32 h=freerdp_settings_get_uint32(c->settings,FreeRDP_DesktopHeight);
    if(!w||!h||w>8192||h>8192||(uint64_t)w*h>16777216) return FALSE;
    return gdi_resize(c->gdi,w,h);
}
static UINT display_caps(DispClientContext* disp, UINT32 n, UINT32 a, UINT32 b) {
    Session* s=disp->custom;
    if(!s) return CHANNEL_RC_OK;
    pthread_mutex_lock(&s->display_lock);
    if(s->display==disp) {
        const uint64_t area=(uint64_t)a*b;
        s->max_pixels=(n && area) ? (area > 16777216/n ? 16777216 : area*n) : 0;
        SetEvent(s->wake);
    }
    pthread_mutex_unlock(&s->display_lock);
    return CHANNEL_RC_OK;
}
static void connected(void* ctx,const ChannelConnectedEventArgs* e) {
    Session* s=(Session*)ctx;
    if(e->pInterface && strcmp(e->name,CLIPRDR_SVC_CHANNEL_NAME)==0)
        clip_attach(s,(CliprdrClientContext*)e->pInterface);
    if(e->pInterface && strcmp(e->name,DISP_DVC_CHANNEL_NAME)==0) {
        pthread_mutex_lock(&s->display_lock);
        s->max_pixels=0;
        s->display=(DispClientContext*)e->pInterface;
        s->display->custom=s;
        s->display->DisplayControlCaps=display_caps;
        pthread_mutex_unlock(&s->display_lock);
    }
    freerdp_client_OnChannelConnectedEventHandler(ctx,e);
}
static void detached(void* ctx,const ChannelDisconnectedEventArgs* e) {
    Session* s=(Session*)ctx;
    if(strcmp(e->name,CLIPRDR_SVC_CHANNEL_NAME)==0) {
        s->clipboard=NULL;
        vk_clip_ready(s->owner,0);
    }
    if(strcmp(e->name,DISP_DVC_CHANNEL_NAME)==0) {
        pthread_mutex_lock(&s->display_lock);
        s->display=NULL;
        s->max_pixels=0;
        pthread_mutex_unlock(&s->display_lock);
    }
    freerdp_client_OnChannelDisconnectedEventHandler(ctx,e);
}
static UINT32 millimeters(UINT32 pixels, UINT32 scale) {
    const UINT32 denom=96*scale;
    const UINT32 mm=(pixels*2540+denom/2)/denom;
    return mm<10 ? 10 : mm;
}
// Sent from the RDP worker only. A missing channel is a supported fallback.
int vk_layout(Session* s, UINT32 w, UINT32 h) {
    if(w<200 || h<200 || w>8192 || h>8192 || (w%2) || (uint64_t)w*h>16777216) return -1;
    int result=0;
    pthread_mutex_lock(&s->display_lock);
    if (s->display && s->max_pixels && s->display->SendMonitorLayout) {
        if((uint64_t)w*h>s->max_pixels) {
            double f=sqrt((double)s->max_pixels/((double)w*h));
            w=((UINT32)(w*f)) & ~1u;
            h=(UINT32)(h*f);
        }
        if(w>=200 && h>=200) {
            DISPLAY_CONTROL_MONITOR_LAYOUT m={0};
            m.Flags=DISPLAY_CONTROL_MONITOR_PRIMARY;
            m.Width=w; m.Height=h;
            m.PhysicalWidth=millimeters(w,s->scale);
            m.PhysicalHeight=millimeters(h,s->scale);
            m.DesktopScaleFactor=s->scale;
            m.DeviceScaleFactor=100;
            UINT rc=s->display->SendMonitorLayout(s->display,1,&m);
            result=(rc==CHANNEL_RC_OK) ? 1 : -1;
        } else result=-1;
    }
    pthread_mutex_unlock(&s->display_lock);
    return result;
}
static BOOL pre(freerdp* i) {
    return PubSub_SubscribeChannelConnected(i->context->pubSub,connected)>=0 &&
        PubSub_SubscribeChannelDisconnected(i->context->pubSub,detached)>=0;
}
static BOOL post(freerdp* i) {
    rdpContext* c=i->context;
    if(!gdi_init(i,PIXEL_FORMAT_RGBX32)) return FALSE;
    c->update->BeginPaint=begin;
    c->update->EndPaint=end;
    c->update->DesktopResize=resize;
    return TRUE;
}
static void disconnected(freerdp* i) {
    PubSub_UnsubscribeChannelConnected(i->context->pubSub,connected);
    PubSub_UnsubscribeChannelDisconnected(i->context->pubSub,detached);
    gdi_free(i);
}
// FreeRDP passes a PEM chain. Bind trust to the leaf and actual endpoint,
// never to a displayed name, a gateway, or a redirected destination.
static int verify(freerdp* i,const BYTE* pem,size_t len,const char* host,UINT16 port,DWORD flags) {
    if (!pem || !len || len > 4*1024*1024 || !host || !port ||
        (flags & (VERIFY_CERT_FLAG_REDIRECT|VERIFY_CERT_FLAG_GATEWAY|VERIFY_CERT_FLAG_HTTP))) return -1;
    char* copy=calloc(len+1,1);
    if (!copy) return -1;
    memcpy(copy,pem,len);
    rdpCertificate* cert=freerdp_certificate_new_from_pem(copy);
    free(copy);
    if (!cert) return -1;
    size_t length=0,cnLength=0;
    BYTE* der=freerdp_certificate_get_der(cert,&length);
    char* cn=freerdp_certificate_get_common_name(cert,&cnLength);
    freerdp_certificate_free(cert);
    int result=-1;
    if (der && length && vk_cert(((Session*)i->context)->owner,host,port,cn,der,length,
                                  (flags & VERIFY_CERT_FLAG_CHANGED)!=0,
                                  vk_certificate_current(der,length)))
        result=2; // Persistence belongs to Winvela, not FreeRDP's shared known-hosts file.
    free(cn);
    free(der);
    return result;
}
static BOOL init(freerdp* i,rdpContext* c) {
    (void)c;
    i->PreConnect=pre;
    i->PostConnect=post;
    i->PostDisconnect=disconnected;
    i->VerifyX509Certificate=verify;
    // All credentials originate in the UI. Never fall back to a terminal prompt.
    i->AuthenticateEx=NULL;
    i->GetAccessToken=NULL;
    i->RetryDialog=NULL;
    return TRUE;
}
static void nop(freerdp* i, rdpContext* c) { (void)i;(void)c; }
static int ok(rdpContext* c) { (void)c; return 0; }
static void vk_initialize_once(void) {
    (void)freerdp_setApplicationDetails("Winvela","WinvelaRDP",1);
    WLog_SetLogLevel(WLog_GetRoot(),WLOG_ERROR);
    (void)freerdp_register_addin_provider(audio_provider,0);
}
void vk_init(void) {
    static pthread_once_t once=PTHREAD_ONCE_INIT;
    pthread_once(&once,vk_initialize_once);
}
void* vk_new(void* owner) {
    RDP_CLIENT_ENTRY_POINTS ep={0};
    ep.Version=RDP_CLIENT_INTERFACE_VERSION;
    ep.Size=sizeof(RDP_CLIENT_ENTRY_POINTS_V1);
    ep.ContextSize=sizeof(Session);
    ep.ClientNew=init;
    ep.ClientFree=nop;
    ep.ClientStart=ok;
    ep.ClientStop=ok;
    Session* s=(Session*)freerdp_client_context_new(&ep);
    if(!s) return NULL;
    s->owner=owner;
    s->wake=CreateEvent(NULL,FALSE,FALSE,NULL);
    if(!s->wake) { freerdp_client_context_free((rdpContext*)s); return NULL; }
    if(pthread_mutex_init(&s->display_lock,NULL)!=0) {
        CloseHandle(s->wake);freerdp_client_context_free((rdpContext*)s);return NULL;
    }
    s->audio=audio_new();
    if(!s->audio) {
        pthread_mutex_destroy(&s->display_lock);
        CloseHandle(s->wake); freerdp_client_context_free((rdpContext*)s); return NULL;
    }
    return s;
}
#define B(k,v) if(!freerdp_settings_set_bool(q,FreeRDP_##k,(v))) return 0
#define I(k,v) if(!freerdp_settings_set_uint32(q,FreeRDP_##k,(v))) return 0
#define S(k,v) if(!freerdp_settings_set_string(q,FreeRDP_##k,(v))) return 0
int vk_config(Session* s,const char* host,unsigned port,const char* user,const char* domain,const char* pass,unsigned w,unsigned h,unsigned scale,int udp,int fit,int playback,int mic,int live,int pinned) {
    rdpSettings* q=((rdpContext*)s)->settings;
    S(ServerHostname,host); I(ServerPort,port);
    S(Username,user); S(Domain,domain); S(Password,pass);
    B(UseCommonStdioCallbacks,FALSE);
    B(RdpSecurity,FALSE); B(TlsSecurity,TRUE); B(NlaSecurity,TRUE);
    B(ExtSecurity,FALSE); B(NegotiateSecurityLayer,TRUE);
    B(AutoLogonEnabled,TRUE); B(IgnoreCertificate,FALSE); B(AutoAcceptCertificate,FALSE);
    // Unpinned servers keep FreeRDP's ordinary certificate validation.
    // For pinned peers compare even a new CA-valid certificate before NLA.
    B(ExternalCertificateManagement,pinned); B(AutoReconnectionEnabled,FALSE);
    I(TcpConnectTimeout,8000);
    I(DesktopWidth,w); I(DesktopHeight,h); I(ColorDepth,32);
    // Send both fields in TS_UD_CS_CORE. DeviceScaleFactor is not a desktop percentage.
    if (scale < 100 || scale > 500) return 0;
    I(DesktopScaleFactor,scale);
    I(DeviceScaleFactor,100);
    s->scale=scale;
    I(DesktopPhysicalWidth,millimeters(w,scale));
    I(DesktopPhysicalHeight,millimeters(h,scale));
    B(SupportDisplayControl,fit);
    B(DynamicResolutionUpdate,fit);
    B(DesktopResize,TRUE);
    B(SoftwareGdi,TRUE); B(FastPathInput,TRUE); B(FastPathOutput,TRUE);
    B(SupportGraphicsPipeline,TRUE); B(SupportDynamicChannels,TRUE);
    B(RemoteFxCodec,TRUE); B(NSCodec,TRUE); B(GfxH264,TRUE);
    B(GfxAVC444,FALSE); B(GfxAVC444v2,FALSE);
    I(FrameAcknowledge,2); B(DisableWallpaper,TRUE); B(DisableMenuAnims,TRUE);
    B(NetworkAutoDetect,TRUE); I(ConnectionType,CONNECTION_TYPE_AUTODETECT);
    B(RemoteConsoleAudio,FALSE);
    unsigned initial=(playback ? SPEAKER : 0) | (mic ? MICROPHONE : 0);
    s->audio->available=live ? SPEAKER|MICROPHONE : initial;
    atomic_store(&s->audio->enabled,initial);
    B(AudioPlayback,playback || live); B(AudioCapture,mic || live);
    // Register the per-session backend before FreeRDP loads channel defaults.
    // RDPSND can be static (classic) or dynamic. AUDIN is always dynamic.
    if(playback || live) {
        const char* const snd[]={"rdpsnd","sys:winvela"};
        if(!freerdp_client_add_static_channel(q,2,snd) ||
           !freerdp_client_add_dynamic_channel(q,2,snd)) return 0;
    }
    if(mic || live) {
        const char* const in[]={"audin","sys:winvela"};
        if(!freerdp_client_add_dynamic_channel(q,2,in)) return 0;
    }
    B(RedirectClipboard,TRUE);
    B(DeviceRedirection,FALSE); B(RedirectDrives,FALSE); B(RedirectPrinters,FALSE);
    B(SupportMultitransport,udp); B(SupportMultitransportUdp,udp);
    I(MultitransportFlags,udp ? (TRANSPORT_TYPE_UDP_FECR|SOFTSYNC_TCP_TO_UDP|TRANSPORT_TYPE_UDP_PREFERRED) : 0);
    return 1;
}
// The Rust session owns both endpoints. FreeRDP closes its duplicates.
static int vpn_tcp(rdpContext* context, rdpSettings* settings, const char* host, int port, DWORD timeout) {
    Session* s=(Session*)context;
    (void)timeout;
    int fd=s->vpn_stream;
    s->vpn_stream=-1;
    if (fd<0 || !host || port!=(int)freerdp_settings_get_uint32(settings,FreeRDP_ServerPort)
        || strcasecmp(host,freerdp_settings_get_string(settings,FreeRDP_ServerHostname))) return -1;
    return fcntl(fd,F_DUPFD_CLOEXEC,0);
}
int vk_vpn(Session* s,int tcp,int udp) {
    rdpContext* c=(rdpContext*)s;
    const rdpTransportIo* base=freerdp_get_io_callbacks(c);
    if (!base || tcp<0) return 0;
    rdpTransportIo io=*base;
    io.TCPConnect=vpn_tcp;
    io.WinvelaDatagram=udp<0 ? -1 : (INT64)udp+1;
    s->vpn_stream=tcp;
    return freerdp_set_io_callbacks(c,&io);
}
int vk_connect(Session* s) {
    rdpContext* c=(rdpContext*)s;
    if(freerdp_client_start(c)!=0) return 0;
    return freerdp_connect(c->instance);
}
int vk_tick(Session* s) {
    audio_sync(s->audio);
    rdpContext* c=(rdpContext*)s;
    if(freerdp_shall_disconnect_context(c)) return 0;
    HANDLE handles[MAXIMUM_WAIT_OBJECTS];
    handles[0]=s->wake;
    DWORD n=freerdp_get_event_handles(c,handles+1,MAXIMUM_WAIT_OBJECTS-1);
    if(!n||n>=MAXIMUM_WAIT_OBJECTS) return 0;
    DWORD result=WaitForMultipleObjects(n+1,handles,FALSE,500);
    if(result==WAIT_FAILED) return 0;
    if(result==WAIT_OBJECT_0||result==WAIT_TIMEOUT) return 1;
    return freerdp_check_event_handles(c);
}
void vk_notify(Session* s,int aborting) {
    if(aborting) atomic_store(&s->audio->enabled,0);
    SetEvent(s->wake);
    if(aborting) (void)freerdp_abort_connect_context((rdpContext*)s);
}
int vk_udp(Session* s) {
    return freerdp_multitransport_get_tunnel_state((rdpContext*)s,TUNNELTYPE_UDPFECR);
}
uint32_t vk_rtt(Session* s) {
    rdpContext* c=(rdpContext*)s;
    return c->autodetect ? c->autodetect->netCharAverageRTT : 0;
}
int vk_send(Session* s,unsigned kind,unsigned code,unsigned x,unsigned y) {
    rdpInput* in=((rdpContext*)s)->input;
    switch(kind) {
        case 0:return freerdp_input_send_mouse_event(in,code,x,y);
        case 1:return freerdp_input_send_keyboard_event_ex(in,x,y,code);
        case 2:return freerdp_input_send_unicode_keyboard_event(in,0,code)
                  && freerdp_input_send_unicode_keyboard_event(in,KBD_FLAGS_RELEASE,code);
        case 3:return freerdp_input_send_focus_in_event(in,0);
        default:return 0;
    }
}
uint32_t vk_error(Session* s) { return freerdp_get_last_error((rdpContext*)s); }
const char* vk_error_name(uint32_t code) { return freerdp_get_last_error_name(code); }
void vk_free(Session* s) {
    rdpContext* c=(rdpContext*)s;
    struct SessionAudio* audio=s->audio;
    atomic_store(&audio->enabled,0);
    (void)freerdp_disconnect(c->instance);
    (void)freerdp_client_stop(c);
    CloseHandle(s->wake);
    pthread_mutex_destroy(&s->display_lock);
    freerdp_client_context_free(c);
    pthread_mutex_destroy(&audio->lock);
    free(audio);
}
