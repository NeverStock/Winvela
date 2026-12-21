// Per-connection audio devices for both RDPSND transports and AUDIN.
// The UI only updates atomics and wakes the RDP worker. Device operations
// are serialized with channel open/close, never on the AppKit thread.
#include <freerdp/client/channels.h>
#include <freerdp/client/rdpsnd.h>
#include <freerdp/client/audin.h>
#include <freerdp/addin.h>
#include <winpr/cast.h>
#include <stdatomic.h>

enum { SPEAKER=1, MICROPHONE=2 };
typedef struct AudioOut AudioOut;
typedef struct AudioIn AudioIn;
typedef struct SessionAudio {
    pthread_mutex_t lock;
    unsigned available;
    atomic_uint enabled, failed, changes, reset;
    AudioOut* outputs; // FreeRDP can load both static and dynamic devices.
    AudioIn* input;
#if WINVELA_AUDIO_PROBE
    atomic_uint played, dropped, started, stopped;
#endif
} SessionAudio;

static SessionAudio* audio_new(void) {
    SessionAudio* a=calloc(1,sizeof(*a));
    if(!a) return NULL;
    if(pthread_mutex_init(&a->lock,NULL)) {free(a);return NULL;}
    return a;
}

// Bits 0/1: enabled, 2/3: negotiated at login, 4/5: device failed.
unsigned vk_audio_state(Session* s) {
    SessionAudio* a=s->audio;
    return atomic_load(&a->enabled) | (a->available<<2) | (atomic_load(&a->failed)<<4);
}
int vk_audio_set(Session* s,unsigned bit,int on) {
    SessionAudio* a=s->audio;
    if((bit!=SPEAKER && bit!=MICROPHONE) || !(a->available & bit)) return 0;
    atomic_fetch_and(&a->failed,~bit);
    if(on) atomic_fetch_or(&a->enabled,bit);
    else {
        atomic_fetch_and(&a->enabled,~bit);
        atomic_fetch_or(&a->reset,bit);
    }
    atomic_fetch_or(&a->changes,bit);
    SetEvent(s->wake);
    return 1;
}
static void audio_failed(SessionAudio* a,unsigned bit) {
    atomic_fetch_or(&a->failed,bit);
    atomic_fetch_and(&a->enabled,~bit);
    atomic_fetch_or(&a->reset,bit);
    atomic_fetch_or(&a->changes,bit);
}

struct AudioOut {
    rdpsndDevicePlugin api;
    rdpsndDevicePlugin* mac;
    SessionAudio* audio;
    AudioOut* next;
    AUDIO_FORMAT format;
    UINT32 latency,volume;
    BOOL opened,configured,hasVolume;
};
static void output_stop(AudioOut* d) {
    if(d->opened) d->mac->Close(d->mac);
    d->opened=FALSE;
}
static void output_close(rdpsndDevicePlugin* device) {
    AudioOut* d=(AudioOut*)device;
    pthread_mutex_lock(&d->audio->lock);
    output_stop(d);
    d->configured=FALSE;
    pthread_mutex_unlock(&d->audio->lock);
}
static void output_free(rdpsndDevicePlugin* device) {
    AudioOut* d=(AudioOut*)device;
    SessionAudio* a=d->audio;
    pthread_mutex_lock(&a->lock);
    AudioOut** p=&a->outputs;
    while(*p && *p!=d) p=&(*p)->next;
    if(*p) *p=d->next;
    pthread_mutex_unlock(&a->lock);
    d->mac->Free(d->mac);
    free(d);
}
static BOOL output_supports(rdpsndDevicePlugin* device,const AUDIO_FORMAT* fmt) {
    AudioOut* d=(AudioOut*)device;
    return d->mac->FormatSupported(d->mac,fmt);
}
static BOOL output_open(rdpsndDevicePlugin* device,const AUDIO_FORMAT* fmt,UINT32 latency) {
    AudioOut* d=(AudioOut*)device;
    pthread_mutex_lock(&d->audio->lock);
    output_stop(d);
    d->configured=TRUE;
    d->latency=latency;
    d->format=*fmt;
    d->format.cbSize=0;
    d->format.data=NULL;
    pthread_mutex_unlock(&d->audio->lock);
    return TRUE;
}
static BOOL output_volume(rdpsndDevicePlugin* device,UINT32 value) {
    AudioOut* d=(AudioOut*)device;
    pthread_mutex_lock(&d->audio->lock);
    d->volume=value;
    d->hasVolume=TRUE;
    if(d->opened) (void)d->mac->SetVolume(d->mac,value);
    pthread_mutex_unlock(&d->audio->lock);
    return TRUE;
}
static UINT output_play(rdpsndDevicePlugin* device,const BYTE* data,size_t size) {
    AudioOut* d=(AudioOut*)device;
    SessionAudio* a=d->audio;
    UINT latency=0;
    pthread_mutex_lock(&a->lock);
    if(d->configured && (atomic_load(&a->enabled)&SPEAKER) && !(atomic_load(&a->reset)&SPEAKER)) {
        // Do not create an engine, queue packets or change volume when muted.
        if(!d->opened) {
            d->opened=d->mac->Open(d->mac,&d->format,d->latency);
            if(!d->opened) {
                d->mac->Close(d->mac);
                audio_failed(a,SPEAKER);
            }
            else if(d->hasVolume) (void)d->mac->SetVolume(d->mac,d->volume);
        }
        if(d->opened) {
            latency=d->mac->Play(d->mac,data,size);
#if WINVELA_AUDIO_PROBE
            atomic_fetch_add(&a->played,1);
#endif
        }
    }
#if WINVELA_AUDIO_PROBE
    else atomic_fetch_add(&a->dropped,1);
#endif
    pthread_mutex_unlock(&a->lock);
    return latency;
}
static void output_bind(rdpsndPlugin* owner,rdpsndDevicePlugin* device) {
    ((AudioOut*)owner)->mac=device;
}
static UINT VCAPITYPE output_entry(PFREERDP_RDPSND_DEVICE_ENTRY_POINTS ep) {
    Session* s=(Session*)freerdp_rdpsnd_get_context(ep->rdpsnd);
    if(!s || !s->audio) return ERROR_INVALID_PARAMETER;
    PVIRTUALCHANNELENTRY raw=freerdp_channels_load_static_addin_entry("rdpsnd","mac",NULL,0);
    PFREERDP_RDPSND_DEVICE_ENTRY load=WINPR_FUNC_PTR_CAST(raw,PFREERDP_RDPSND_DEVICE_ENTRY);
    if(!load) return ERROR_NOT_FOUND;
    AudioOut* d=calloc(1,sizeof(*d));
    if(!d) return ERROR_OUTOFMEMORY;
    FREERDP_RDPSND_DEVICE_ENTRY_POINTS child=*ep;
    child.rdpsnd=(rdpsndPlugin*)d;
    child.pRegisterRdpsndDevice=output_bind;
    UINT rc=load(&child);
    if(rc || !d->mac) { free(d);return rc ? rc : ERROR_NOT_FOUND; }
    d->mac->rdpsnd=ep->rdpsnd;
    d->api=(rdpsndDevicePlugin){.Open=output_open,.Close=output_close,.Free=output_free,
        .SetVolume=output_volume,.Play=output_play,.FormatSupported=output_supports};
    d->audio=s->audio;
    pthread_mutex_lock(&d->audio->lock);
    d->next=d->audio->outputs;
    d->audio->outputs=d;
    pthread_mutex_unlock(&d->audio->lock);
    ep->pRegisterRdpsndDevice(ep->rdpsnd,&d->api);
    return CHANNEL_RC_OK;
}

struct AudioIn {
    IAudinDevice api;
    IAudinDevice* mac;
    SessionAudio* audio;
    rdpContext* context;
    AUDIO_FORMAT format;
    UINT32 frames;
    AudinReceive send;
    void* user;
    BOOL opened;
};
extern int vk_mic_allowed(void);
#if WINVELA_AUDIO_PROBE
extern UINT VCAPITYPE vk_probe_entry(PFREERDP_AUDIN_DEVICE_ENTRY_POINTS);
#endif
static UINT input_bind(IWTSPlugin* owner,IAudinDevice* device) {
    ((AudioIn*)owner)->mac=device;
    return CHANNEL_RC_OK;
}
static BOOL input_supports(IAudinDevice* device,const AUDIO_FORMAT* f) {
    (void)device;
    return f && f->wFormatTag==1 && f->nChannels==2 && f->wBitsPerSample==16;
}
// AudioQueueStop/Dispose can wait for this callback. Never acquire the device
// lock here. Close drains callbacks before changing the AUDIN target.
static UINT input_packet(const AUDIO_FORMAT* f,const BYTE* data,size_t size,void* owner) {
    AudioIn* d=owner;
    if(!(atomic_load(&d->audio->enabled)&MICROPHONE) ||
        (atomic_load(&d->audio->reset)&MICROPHONE)) return CHANNEL_RC_OK;
    return d->send(f,data,size,d->user);
}
static void input_stop(AudioIn* d) {
    if(d->opened) {
        (void)d->mac->Close(d->mac);
        d->opened=FALSE;
#if WINVELA_AUDIO_PROBE
        atomic_fetch_add(&d->audio->stopped,1);
#endif
    }
}
static BOOL input_load(AudioIn* d) {
#if WINVELA_AUDIO_PROBE
    PFREERDP_AUDIN_DEVICE_ENTRY load=vk_probe_entry;
#else
    if(!vk_mic_allowed()) return FALSE;
    PVIRTUALCHANNELENTRY raw=freerdp_channels_load_static_addin_entry("audin","mac",NULL,0);
    PFREERDP_AUDIN_DEVICE_ENTRY load=WINPR_FUNC_PTR_CAST(raw,PFREERDP_AUDIN_DEVICE_ENTRY);
    if(!load) return FALSE;
#endif
    if(d->mac) return TRUE;
    // The native device itself may ask macOS for access at registration.
    // Never instantiate it when only the protocol channel is armed.
    char* argv[]={"audin"};
    ADDIN_ARGV args={.argc=1,.argv=argv};
    FREERDP_AUDIN_DEVICE_ENTRY_POINTS child={.plugin=(IWTSPlugin*)d,
        .pRegisterAudinDevice=input_bind,.args=&args,.rdpcontext=d->context};
    return load(&child)==CHANNEL_RC_OK && d->mac;
}
static void input_start(AudioIn* d) {
    if(!d->send || d->opened || !(atomic_load(&d->audio->enabled)&MICROPHONE)
       || (atomic_load(&d->audio->reset)&MICROPHONE)) return;
    if(!input_load(d) || d->mac->SetFormat(d->mac,&d->format,d->frames)) {
        audio_failed(d->audio,MICROPHONE);
        return;
    }
    if(!(atomic_load(&d->audio->enabled)&MICROPHONE) ||
       (atomic_load(&d->audio->reset)&MICROPHONE)) return;
    if(d->mac->Open(d->mac,input_packet,d)) {
        audio_failed(d->audio,MICROPHONE);
        return;
    }
    d->opened=TRUE;
#if WINVELA_AUDIO_PROBE
    atomic_fetch_add(&d->audio->started,1);
#endif
}
static UINT input_format(IAudinDevice* device,const AUDIO_FORMAT* fmt,UINT32 frames) {
    AudioIn* d=(AudioIn*)device;
    pthread_mutex_lock(&d->audio->lock);
    input_stop(d);
    d->frames=frames;
    d->format=*fmt;
    d->format.cbSize=0;
    d->format.data=NULL;
    pthread_mutex_unlock(&d->audio->lock);
    return CHANNEL_RC_OK;
}
static UINT input_open(IAudinDevice* device,AudinReceive send,void* user) {
    AudioIn* d=(AudioIn*)device;
    pthread_mutex_lock(&d->audio->lock);
    input_stop(d);
    d->send=send;
    d->user=user;
    input_start(d);
    pthread_mutex_unlock(&d->audio->lock);
    return CHANNEL_RC_OK;
}
static UINT input_close(IAudinDevice* device) {
    AudioIn* d=(AudioIn*)device;
    pthread_mutex_lock(&d->audio->lock);
    input_stop(d);
    d->send=NULL;
    d->user=NULL;
    pthread_mutex_unlock(&d->audio->lock);
    return CHANNEL_RC_OK;
}
static UINT input_free(IAudinDevice* device) {
    AudioIn* d=(AudioIn*)device;
    pthread_mutex_lock(&d->audio->lock);
    if(d->audio->input==d) d->audio->input=NULL;
    input_stop(d);
    if(d->mac) (void)d->mac->Free(d->mac);
    pthread_mutex_unlock(&d->audio->lock);
    free(d);
    return CHANNEL_RC_OK;
}
static UINT VCAPITYPE input_entry(PFREERDP_AUDIN_DEVICE_ENTRY_POINTS ep) {
    Session* s=(Session*)ep->rdpcontext;
    if(!s || !s->audio) return ERROR_INVALID_PARAMETER;
    AudioIn* d=calloc(1,sizeof(*d));
    if(!d) return ERROR_OUTOFMEMORY;
    d->api=(IAudinDevice){.Open=input_open,.Close=input_close,.Free=input_free,
        .SetFormat=input_format,.FormatSupported=input_supports};
    d->audio=s->audio;
    d->context=ep->rdpcontext;
    UINT rc=ep->pRegisterAudinDevice(ep->plugin,&d->api);
    if(rc!=CHANNEL_RC_OK) {free(d);return rc;}
    pthread_mutex_lock(&d->audio->lock);
    d->audio->input=d;
    pthread_mutex_unlock(&d->audio->lock);
    return CHANNEL_RC_OK;
}

static void audio_sync(SessionAudio* a) {
    if(!atomic_exchange(&a->changes,0)) return;
    pthread_mutex_lock(&a->lock);
    // Keep the reset bit set until the old queue has drained. Even an
    // immediate off/on pair must never forward samples from the old queue.
    unsigned reset=atomic_load(&a->reset);
    if(reset&SPEAKER)
        for(AudioOut* d=a->outputs;d;d=d->next) output_stop(d);
    if(a->input && (reset&MICROPHONE)) input_stop(a->input);
    atomic_fetch_and(&a->reset,~reset);
    if(a->input) input_start(a->input);
    pthread_mutex_unlock(&a->lock);
}
static PVIRTUALCHANNELENTRY audio_provider(LPCSTR name,LPCSTR backend,LPCSTR type,DWORD flags) {
    if(name && backend && !strcmp(backend,"winvela")) {
        if(!strcmp(name,"rdpsnd")) return WINPR_FUNC_PTR_CAST(&output_entry,PVIRTUALCHANNELENTRY);
        if(!strcmp(name,"audin")) return WINPR_FUNC_PTR_CAST(&input_entry,PVIRTUALCHANNELENTRY);
    }
    return freerdp_channels_load_static_addin_entry(name,backend,type,flags);
}
#if WINVELA_AUDIO_PROBE
void vk_audio_counts(Session* s,unsigned* counts) {
    SessionAudio* a=s->audio;
    counts[0]=atomic_load(&a->played);
    counts[1]=atomic_load(&a->dropped);
    counts[2]=atomic_load(&a->started);
    counts[3]=atomic_load(&a->stopped);
}
#endif
