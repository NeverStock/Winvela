// Compiled for the dedicated loopback test only. No capture frameworks,
// physical input devices or recordings. Send one identifiable PCM packet.
#include <freerdp/client.h>
#include <freerdp/client/cmdline.h>
#include <freerdp/client/channels.h>
#include <freerdp/client/audin.h>
#include <freerdp/addin.h>
#include <pthread.h>
#include <unistd.h>

typedef struct {
    IAudinDevice device;
    AUDIO_FORMAT fmt;
    AudinReceive send;
    void* user;
    pthread_t worker;
    BOOL started;
} Probe;
static void* generate(void* userdata) {
    Probe* p=userdata;
    usleep(120000);
    BYTE packet[441*4]={0x34,0x12,0x78,0x56};
    if(p->send(&p->fmt,packet,sizeof(packet),p->user)!=CHANNEL_RC_OK)
        fprintf(stderr,"audio probe send failed\n");
    return NULL;
}
static BOOL supports(IAudinDevice* device,const AUDIO_FORMAT* f) {
    (void)device;
    return f && f->nChannels==2 && f->wFormatTag==1 && f->wBitsPerSample==16;
}
static UINT format(IAudinDevice* device,const AUDIO_FORMAT* f,UINT32 frames) {
    (void)frames;
    ((Probe*)device)->fmt=*f;
    return CHANNEL_RC_OK;
}
static UINT start(IAudinDevice* device,AudinReceive send,void* user) {
    Probe* p=(Probe*)device;
    p->send=send;
    p->user=user;
    if(pthread_create(&p->worker,NULL,generate,p)!=0)return ERROR_INTERNAL_ERROR;
    p->started=TRUE;
    return CHANNEL_RC_OK;
}
static UINT stop(IAudinDevice* device) {
    Probe* p=(Probe*)device;
    if(p->started) {pthread_join(p->worker,NULL);p->started=FALSE;}
    return CHANNEL_RC_OK;
}
static UINT destroy(IAudinDevice* device) {
    stop(device);
    free(device);
    return CHANNEL_RC_OK;
}
UINT VCAPITYPE vk_probe_entry(PFREERDP_AUDIN_DEVICE_ENTRY_POINTS entry) {
    Probe* p=calloc(1,sizeof(*p));
    if(!p)return ERROR_OUTOFMEMORY;
    p->device.FormatSupported=supports;
    p->device.SetFormat=format;
    p->device.Open=start;
    p->device.Close=stop;
    p->device.Free=destroy;
    UINT rc=entry->pRegisterAudinDevice(entry->plugin,&p->device);
    if(rc!=CHANNEL_RC_OK)free(p);
    return rc;
}
