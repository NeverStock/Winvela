// Separate transient MS-RA viewer. This context is never a Rust Session.
// It has its own consent-gated input path, no saved credentials or redirection.
#include <stdatomic.h>
#include <string.h>
#include <time.h>
#include <openssl/evp.h>
#include <freerdp/client.h>
#include <freerdp/addin.h>
#include <freerdp/client/channels.h>
#include <freerdp/channels/channels.h>
#include <freerdp/client/encomsp.h>
#include <freerdp/client/remdesk.h>
#include <freerdp/input.h>
#include <freerdp/channels/remdesk.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/settings.h>
#include <winpr/synch.h>
#include <winpr/sysinfo.h>
#include "../mac/Bridge.h"

extern void winvela_set_assistance_handler(rdpContext*,BOOL (*)(rdpContext*,UINT32,UINT32));
enum { KEY_OK=1, VERIFYING=2, CONFIRMED=4, MAY_VIEW=8, SENT=16, READY=31 };
typedef struct { uint64_t grant; uint32_t kind,code,x,y; } ViewInput;
enum { INPUT_CAPACITY=256 };
typedef struct {
    rdpClientContext client;
    atomic_int progress;
    atomic_int error;
    atomic_uint result;
    atomic_bool cancel;
    char expected[104];
    int64_t expires;
    UINT64 started;
    BOOL startedClient;
    BOOL connected;
    BOOL haveParticipant;
    BOOL registeredWithoutAccess;
    BOOL dirty;
    EncomspClientContext* participants;
    pcEncomspChangeParticipantControlLevel sendLevel;
    RemdeskClientContext* remdesk;
    void (*receiveControl)(rdpContext*,const BYTE*,size_t);
    atomic_uint_fast64_t control;
    atomic_uint_fast64_t requestedAt;
    atomic_uint head,tail;
    ViewInput input[INPUT_CAPACITY];
    // Worker-only state. Release only inputs that actually reached the wire.
    bool heldKeys[512];
    UINT16 heldButtons,lastX,lastY;
    HANDLE wake;
} Viewer;

static BOOL fail_view(Viewer* v,int code) {
    int zero=0;
    atomic_compare_exchange_strong(&v->error,&zero,code);
    return FALSE;
}
static UINT16 le16(const BYTE* p) { return (UINT16)(p[0] | ((UINT16)p[1]<<8)); }
static UINT32 le32(const BYTE* p) { return le16(p) | ((UINT32)le16(p+2)<<16); }

#include "assistance_control.h"

// MS-RDPBCGR 2.2.1.4.3.1.1. Bind the exact on-wire PublicKeyBlob to KH2.
// Do not substitute a TLS certificate fingerprint, a TOFU prompt or the legacy KH.
static BOOL matches_key(rdpSettings* settings,const char* expected) {
    const UINT32 level=freerdp_settings_get_uint32(settings,FreeRDP_EncryptionLevel);
    const UINT32 method=freerdp_settings_get_uint32(settings,FreeRDP_EncryptionMethods);
    if(!freerdp_settings_get_bool(settings,FreeRDP_UseRdpSecurityLayer) ||
       !((method==ENCRYPTION_METHOD_128BIT &&
          (level==ENCRYPTION_LEVEL_HIGH || level==ENCRYPTION_LEVEL_CLIENT_COMPATIBLE)) ||
         (method==ENCRYPTION_METHOD_FIPS && level==ENCRYPTION_LEVEL_FIPS))) return FALSE;
    const BYTE* cert=freerdp_settings_get_pointer(settings,FreeRDP_ServerCertificate);
    const size_t length=freerdp_settings_get_uint32(settings,FreeRDP_ServerCertificateLength);
    if(!cert || length<16 || (le32(cert)&0x7fffffff)!=1 ||
       le32(cert+4)!=1 || le32(cert+8)!=1 || le16(cert+12)!=6) return FALSE;
    const size_t size=le16(cert+14);
    const BYTE* blob=cert+16;
    if(size<28+128 || size>length-16 || memcmp(blob,"RSA1",4) ||
       le32(blob+4)!=size-20 || le32(blob+8)!=(size-28)*8 || le32(blob+12)!=size-29) return FALSE;
    const EVP_MD* algorithm=NULL;
    if(!strncmp(expected,"SHA256:",7)) algorithm=EVP_sha256();
    if(!strncmp(expected,"SHA384:",7)) algorithm=EVP_sha384();
    if(!strncmp(expected,"SHA512:",7)) algorithm=EVP_sha512();
    BYTE digest[EVP_MAX_MD_SIZE],base64[4*((EVP_MAX_MD_SIZE+2)/3)+1];
    unsigned int count=0;
    return algorithm && EVP_Digest(blob,size,digest,&count,algorithm,NULL)==1 &&
           EVP_EncodeBlock(base64,digest,(int)count)>0 && !strcmp((const char*)base64,expected+7);
}

static BOOL event(rdpContext* c,UINT32 type,UINT32 value) {
    Viewer* v=(Viewer*)c;
    if(atomic_load(&v->cancel) || atomic_load(&v->error)) return FALSE;
    if(time(NULL)>=v->expires && type<=3) return fail_view(v,WV_RA_EXPIRED);
    const int state=atomic_load(&v->progress);
    switch(type) {
        case 1: // Before Security Exchange and Client Info
            if(state || !matches_key(c->settings,v->expected)) return fail_view(v,WV_RA_KEY);
            atomic_fetch_or(&v->progress,KEY_OK);
            return TRUE;
        case 2: // About to answer a v2 version announcement
            if(!(state&KEY_OK) || (state&VERIFYING)) return fail_view(v,WV_RA_FAILED);
            atomic_fetch_or(&v->progress,VERIFYING);
            return TRUE;
        case 5: // VERIFY_PASSWORD queued successfully on the REMDESK worker
            if(!(state&VERIFYING)) return fail_view(v,WV_RA_FAILED);
            atomic_fetch_or(&v->progress,SENT);
            return TRUE;
        case 3: // Password success alone is not permission to display frames
            atomic_store(&v->result,value);
            if(!(state&SENT)) return fail_view(v,WV_RA_FAILED);
            if(value==REMDESK_ERROR_HELPEERESPONSEPENDING || value==REMDESK_ERROR_HELPEECONSIDERINGHELP)
                return TRUE;
            if(value==REMDESK_ERROR_PASSWORDS_DONT_MATCH || value==REMDESK_ERROR_INVALIDPASSWORD)
                return fail_view(v,WV_RA_PASSWORD);
            if(value==REMDESK_ERROR_HELPSESSIONEXPIRED) return fail_view(v,WV_RA_EXPIRED);
            if(value!=REMDESK_ERROR_NOERROR && value!=REMDESK_ERROR_HELPEESAIDYES)
                return fail_view(v,WV_RA_DENIED);
            atomic_fetch_or(&v->progress,CONFIRMED);
            return TRUE;
        default: return fail_view(v,WV_RA_CLOSED);
    }
}

static UINT joined(EncomspClientContext* ch,const ENCOMSP_PARTICIPANT_CREATED_PDU* p) {
    Viewer* v=ch->custom;
    if(p->Flags & ENCOMSP_IS_PARTICIPANT) {
        if(v->haveParticipant && ch->participantId!=p->ParticipantId) {
            fail_view(v,WV_RA_CLOSED);
            return CHANNEL_RC_OK;
        }
        if(!v->haveParticipant) {
            v->registeredWithoutAccess=!(p->Flags & ENCOMSP_MAY_VIEW);
            v->haveParticipant=TRUE;
            ch->participantId=p->ParticipantId;
        }
    }
    // MS-RDPEMC 4.1.2. A later Participant-Created PDU can update the
    // local participant without repeating IS_PARTICIPANT. Ignore other IDs.
    if(v->haveParticipant && p->ParticipantId==ch->participantId) {
        const int state=atomic_load(&v->progress);
        // Windows 11 replaces the existing view level with interaction on
        // approval. Only an update for our ID during a live request qualifies.
        if(state==READY && p->Flags==ENCOMSP_MAY_INTERACT) {
            const uint64_t pending=atomic_load(&v->control);
            if(phase(pending)==WV_RC_PENDING && !overdue(v) && watching(v))
                transition(v,pending,WV_RC_ACTIVE);
            return CHANNEL_RC_OK;
        }
        if(!(p->Flags&ENCOMSP_MAY_INTERACT)) revoke_if_active(v);
        if(!(p->Flags & ENCOMSP_MAY_VIEW)) {
            if(state&MAY_VIEW) fail_view(v,WV_RA_CLOSED);
        } else if(!(state&MAY_VIEW)) {
            // Windows 11 can grant access with an explicit ENCOMSP update
            // after consent, without a separate successful REMDESK result.
            // Only a transition for our previously restricted ID qualifies.
            if(time(NULL)>=v->expires) fail_view(v,WV_RA_EXPIRED);
            else if(!(state&SENT)) fail_view(v,WV_RA_FAILED);
            else if(v->registeredWithoutAccess && p->Flags==ENCOMSP_MAY_VIEW &&
                    atomic_load(&v->result)==0)
                atomic_fetch_or(&v->progress,CONFIRMED|MAY_VIEW);
            else atomic_fetch_or(&v->progress,MAY_VIEW);
        }
    }
    return CHANNEL_RC_OK;
}
static UINT removed(EncomspClientContext* ch,const ENCOMSP_PARTICIPANT_REMOVED_PDU* p) {
    Viewer* v=ch->custom;
    if(v->haveParticipant && p->ParticipantId==ch->participantId) fail_view(v,WV_RA_CLOSED);
    return CHANNEL_RC_OK;
}
static UINT paused(EncomspClientContext* ch,const ENCOMSP_GRAPHICS_STREAM_PAUSED_PDU* p) {
    (void)p;
    fail_view(ch->custom,WV_RA_CLOSED);
    return CHANNEL_RC_OK;
}
static void channel(void* ctx,const ChannelConnectedEventArgs* e) {
    Viewer* v=ctx;
    if(!strcmp(e->name,REMDESK_SVC_CHANNEL_NAME) && e->pInterface) {
        v->remdesk=e->pInterface;
        v->receiveControl=control_received;
        v->remdesk->custom=&v->receiveControl;
    }
    if(!strcmp(e->name,ENCOMSP_SVC_CHANNEL_NAME) && e->pInterface) {
        EncomspClientContext* ch=e->pInterface;
        ch->custom=ctx;
        ch->ParticipantCreated=joined;
        ch->ParticipantRemoved=removed;
        // Retain the sender privately. Never echo an inbound level request.
        v->participants=ch;
        v->sendLevel=ch->ChangeParticipantControlLevel;
        ch->ChangeParticipantControlLevel=NULL;
        ch->GraphicsStreamPaused=paused;
    }
}
static void detached_view(void* ctx,const ChannelDisconnectedEventArgs* e) {
    if(!strcmp(e->name,ENCOMSP_SVC_CHANNEL_NAME) || !strcmp(e->name,REMDESK_SVC_CHANNEL_NAME))
        fail_view(ctx,WV_RA_CLOSED);
}
static BOOL pre_view(freerdp* i) {
    return PubSub_SubscribeChannelConnected(i->context->pubSub,channel)>=0 &&
           PubSub_SubscribeChannelDisconnected(i->context->pubSub,detached_view)>=0;
}
static BOOL size_ok(rdpContext* c) {
    UINT32 w=freerdp_settings_get_uint32(c->settings,FreeRDP_DesktopWidth);
    UINT32 h=freerdp_settings_get_uint32(c->settings,FreeRDP_DesktopHeight);
    return w && h && w<=8192 && h<=8192 && (uint64_t)w*h<=16777216;
}
static BOOL resize_view(rdpContext* c) {
    return size_ok(c) && gdi_resize(c->gdi,freerdp_settings_get_uint32(c->settings,FreeRDP_DesktopWidth),
                                    freerdp_settings_get_uint32(c->settings,FreeRDP_DesktopHeight));
}
static BOOL begin_view(rdpContext* c) {
    c->gdi->primary->hdc->hwnd->invalid->null=TRUE;
    return TRUE;
}
static BOOL end_view(rdpContext* c) {
    if(!c->gdi->primary->hdc->hwnd->invalid->null) ((Viewer*)c)->dirty=TRUE;
    return TRUE;
}
static BOOL post_view(freerdp* i) {
    rdpContext* c=i->context;
    if(!size_ok(c) || !gdi_init(i,PIXEL_FORMAT_RGBX32)) return FALSE;
    c->update->BeginPaint=begin_view;
    c->update->EndPaint=end_view;
    c->update->DesktopResize=resize_view;
    return TRUE;
}
static void close_view(freerdp* i) {
    PubSub_UnsubscribeChannelConnected(i->context->pubSub,channel);
    PubSub_UnsubscribeChannelDisconnected(i->context->pubSub,detached_view);
    gdi_free(i);
}
static BOOL no_redirect(freerdp* i) { (void)i;return FALSE; }
// Loading generic FreeRDP channel defaults implicitly adds sound, devices
// and dynamic channels. Only these two built-in static channels belong here.
static BOOL view_channels(freerdp* i) {
    rdpContext* c=i->context;
    const char* names[]={ENCOMSP_SVC_CHANNEL_NAME,REMDESK_SVC_CHANNEL_NAME};
    for(unsigned n=0;n<2;n++) {
        PVIRTUALCHANNELENTRY entry=freerdp_channels_load_static_addin_entry(names[n],NULL,NULL,
            FREERDP_ADDIN_CHANNEL_STATIC|FREERDP_ADDIN_CHANNEL_ENTRYEX);
        if(!entry || freerdp_channels_client_load_ex(c->channels,c->settings,
           WINPR_FUNC_PTR_CAST(entry,PVIRTUALCHANNELENTRYEX),c->settings)!=0) return FALSE;
    }
    return TRUE;
}
static BOOL new_view(freerdp* i,rdpContext* c) {
    (void)c;
    i->LoadChannels=view_channels;
    i->PreConnect=pre_view;
    i->PostConnect=post_view;
    i->PostDisconnect=close_view;
    i->Redirect=no_redirect;
    i->AuthenticateEx=NULL;
    i->GetAccessToken=NULL;
    i->RetryDialog=NULL;
    return TRUE;
}
static int client_ok(rdpContext* c) {(void)c;return 0;}
static void dispose(freerdp* i,rdpContext* c) {(void)i;(void)c;}

static BOOL configure(rdpSettings* q,const char* host,UINT16 port,int64_t sid,const char* id,
                      const char* stub,const char* password) {
#define FLAG(k,v) if(!freerdp_settings_set_bool(q,FreeRDP_##k,(v))) return FALSE
#define NUM(k,v) if(!freerdp_settings_set_uint32(q,FreeRDP_##k,(v))) return FALSE
#define STR(k,v) if(!freerdp_settings_set_string(q,FreeRDP_##k,(v))) return FALSE
    STR(ServerHostname,host);NUM(ServerPort,port);
    // The TCP transport SID selects a session before X.224. It is distinct
    // from the invitation auth ID sent after the server key check.
    // A zero SID denotes a direct listener. It expects X.224 immediately.
    if(sid>0) {NUM(PreconnectionId,(UINT32)sid);FLAG(SendPreconnectionPdu,TRUE);}
    STR(ClientHostname,"Winvela");STR(Username,"Winvela");STR(Password,NULL);STR(Domain,NULL);
    STR(RemoteAssistanceSessionId,id);STR(RemoteAssistancePassStub,stub);
    STR(RemoteAssistancePassword,password);
    FLAG(RemoteAssistanceMode,TRUE);FLAG(RemoteAssistanceRequestControl,FALSE);
    FLAG(EncomspVirtualChannel,TRUE);FLAG(RemdeskVirtualChannel,TRUE);
    // This isolated MS-RA v2 path requires Standard RDP Security with an
    // invitation-bound server key. It cannot enter a normal RDP login.
    FLAG(RdpSecurity,TRUE);FLAG(TlsSecurity,FALSE);FLAG(NlaSecurity,FALSE);FLAG(ExtSecurity,FALSE);
    NUM(EncryptionMethods,ENCRYPTION_METHOD_128BIT|ENCRYPTION_METHOD_FIPS);
    FLAG(UseCommonStdioCallbacks,FALSE);FLAG(AutoLogonEnabled,FALSE);
    FLAG(AutoReconnectionEnabled,FALSE);FLAG(GatewayEnabled,FALSE);
    FLAG(SupportDynamicChannels,FALSE);FLAG(SupportGraphicsPipeline,FALSE);
    FLAG(SupportMultitransport,FALSE);FLAG(NetworkAutoDetect,FALSE);
    FLAG(RedirectClipboard,FALSE);FLAG(DeviceRedirection,FALSE);FLAG(RedirectDrives,FALSE);
    FLAG(RedirectPrinters,FALSE);FLAG(RedirectSmartCards,FALSE);
    FLAG(AudioPlayback,FALSE);FLAG(AudioCapture,FALSE);
    FLAG(SoftwareGdi,TRUE);FLAG(DesktopResize,TRUE);FLAG(RemoteFxCodec,TRUE);
    NUM(DesktopWidth,1280);NUM(DesktopHeight,800);NUM(ColorDepth,32);NUM(TcpConnectTimeout,8000);
    return TRUE;
#undef FLAG
#undef NUM
#undef STR
}

void *vk_view_new(const char* host,uint16_t port,int64_t sid,const char* id,const char* stub,
                  const char* password,const char* expected,int64_t expires) {
    if(sid < -1 || sid>UINT32_MAX || !host || !*host || !port || !id || !*id || !password || !*password || !stub || !*stub ||
       !expected || strlen(expected)>=sizeof(((Viewer*)0)->expected) ||
       (strncmp(expected,"SHA256:",7) && strncmp(expected,"SHA384:",7) && strncmp(expected,"SHA512:",7)) ||
       time(NULL)>=expires) return NULL;
    RDP_CLIENT_ENTRY_POINTS ep={0};
    ep.Version=RDP_CLIENT_INTERFACE_VERSION;
    ep.Size=sizeof(RDP_CLIENT_ENTRY_POINTS_V1);
    ep.ContextSize=sizeof(Viewer);
    ep.ClientNew=new_view;
    ep.ClientFree=dispose;
    ep.ClientStart=client_ok;
    ep.ClientStop=client_ok;
    rdpContext* c=freerdp_client_context_new(&ep);
    if(!c) return NULL;
    if(!configure(c->settings,host,port,sid,id,stub,password)) {
        freerdp_client_context_free(c);return NULL;
    }
    Viewer* v=(Viewer*)c;
    atomic_init(&v->progress,0);
    atomic_init(&v->error,0);
    atomic_init(&v->result,0);
    atomic_init(&v->cancel,false);
    atomic_init(&v->control,WV_RC_VIEW);
    atomic_init(&v->requestedAt,0);
    atomic_init(&v->head,0);
    atomic_init(&v->tail,0);
    v->wake=CreateEvent(NULL,FALSE,FALSE,NULL);
    if(!v->wake) {freerdp_client_context_free(c);return NULL;}
    v->expires=expires;
    memcpy(v->expected,expected,strlen(expected)+1);
    winvela_set_assistance_handler(c,event);
    return v;
}

uint32_t vk_view_result(void* ptr) {
    return atomic_load(&((Viewer*)ptr)->result);
}

int vk_view_state(void* ptr) {
    Viewer* v=ptr;
    int error=atomic_load(&v->error);
    if(error) return error;
    if(atomic_load(&v->cancel)) return WV_RA_CLOSED;
    int state=atomic_load(&v->progress);
    if(state==READY) return WV_RA_WATCHING;
    if(time(NULL)>=v->expires) return WV_RA_EXPIRED;
    if(v->started && GetTickCount64()-v->started>90000) return WV_RA_FAILED;
    return state ? WV_RA_WAITING : WV_RA_CONNECTING;
}

// Only the session worker calls step and free. The UI can cancel at any point.
static int step_view(void* ptr,void* target,ViewFrame sink) {
    Viewer* v=ptr;
    rdpContext* c=ptr;
    int state=vk_view_state(v);
    if(state<0) return state;
    if(!v->startedClient) {
        v->started=GetTickCount64();
        if(freerdp_client_start(c)!=0) return WV_RA_FAILED;
        v->startedClient=TRUE;
        v->connected=freerdp_connect(c->instance);
    } else if(v->connected) {
        HANDLE handles[MAXIMUM_WAIT_OBJECTS];
        DWORD n=freerdp_get_event_handles(c,handles,MAXIMUM_WAIT_OBJECTS-1);
        if(!n || n>=MAXIMUM_WAIT_OBJECTS) return WV_RA_FAILED;
        handles[n++]=v->wake;
        DWORD rc=WaitForMultipleObjects(n,handles,FALSE,50);
        if(rc==WAIT_FAILED || (rc!=WAIT_TIMEOUT && !freerdp_check_event_handles(c))) v->connected=FALSE;
    }
    state=vk_view_state(v);
    if(state<0) return state;
    if(!v->connected || freerdp_shall_disconnect_context(c))
        return state==WV_RA_WATCHING ? WV_RA_CLOSED : WV_RA_FAILED;
    if(state==WV_RA_WATCHING && !service_control(v)) return WV_RA_CLOSED;
    if(state==WV_RA_WATCHING && v->dirty && sink && c->gdi) {
        rdpGdi* g=c->gdi;
        if(g->primary_buffer && g->width>0 && g->height>0 && g->stride>=4*(UINT32)g->width &&
           (uint64_t)g->stride*g->height<=67108864 && vk_view_state(v)==WV_RA_WATCHING)
            v->dirty=!sink(target,g->primary_buffer,g->width,g->height,g->stride);
    }
    return state;
}

int vk_view_step(void* ptr,void* target,ViewFrame sink) {
    const int state=step_view(ptr,target,sink);
    if(state<0) fail_view(ptr,state);
    return state;
}

void vk_view_cancel(void* ptr) {
    Viewer* v=ptr;
    atomic_store(&v->cancel,true);
    (void)freerdp_abort_connect_context((rdpContext*)ptr);
}

void vk_view_free(void* ptr) {
    Viewer* v=ptr;
    rdpContext* c=ptr;
    if(v->startedClient) {
        (void)freerdp_disconnect(c->instance);
        (void)freerdp_client_stop(c);
    }
    CloseHandle(v->wake);
    freerdp_client_context_free(c);
}
