// CLIPRDR wire adapter. Session ownership, cancellation and payloads live in Rust.
extern void vk_clip_ready(void*, int);
extern void vk_clip_ack(void*, int);
extern void vk_clip_remote(void*, UINT32, UINT32);
extern void vk_file_capability(void*, int, int);
extern UINT vk_file_serve(void*,CliprdrClientContext*,UINT32,UINT32,UINT32,UINT64,UINT32);
extern void vk_file_received(void*,UINT32,const BYTE*,UINT32);
#define VC_FILES 0xC001u
extern void vk_clip_received(void*, const BYTE*, UINT32);
extern UINT vk_clip_serve(void*, CliprdrClientContext*, UINT32);

static UINT clip_caps(CliprdrClientContext* c, const CLIPRDR_CAPABILITIES* caps) {
    if(caps->cCapabilitiesSets && caps->capabilitySets &&
       caps->capabilitySets->capabilitySetType==CB_CAPSTYPE_GENERAL &&
       caps->capabilitySets->capabilitySetLength>=CB_CAPSTYPE_GENERAL_LEN) {
        const CLIPRDR_GENERAL_CAPABILITY_SET* g=(const void*)caps->capabilitySets;
        vk_file_capability(c->custom,(g->generalFlags & CB_STREAM_FILECLIP_ENABLED)!=0,
                           (g->generalFlags & CB_HUGE_FILE_SUPPORT_ENABLED)!=0);
    }
    return CHANNEL_RC_OK;
}
static UINT clip_ready(CliprdrClientContext* c, const CLIPRDR_MONITOR_READY* msg) {
    (void)msg;
    CLIPRDR_GENERAL_CAPABILITY_SET gen={CB_CAPSTYPE_GENERAL,CB_CAPSTYPE_GENERAL_LEN,
                                        CB_CAPS_VERSION_2,CB_USE_LONG_FORMAT_NAMES |
                                        CB_STREAM_FILECLIP_ENABLED | CB_FILECLIP_NO_FILE_PATHS |
                                        CB_HUGE_FILE_SUPPORT_ENABLED};
    CLIPRDR_CAPABILITIES caps={0};
    caps.common.msgType=CB_CLIP_CAPS;
    caps.cCapabilitiesSets=1;
    caps.capabilitySets=(CLIPRDR_CAPABILITY_SET*)&gen;
    UINT rc=c->ClientCapabilities(c,&caps);
    if(rc==CHANNEL_RC_OK) vk_clip_ready(c->custom,1);
    return rc;
}
static UINT clip_ack(CliprdrClientContext* c,const CLIPRDR_FORMAT_LIST_RESPONSE* msg) {
    vk_clip_ack(c->custom,(msg->common.msgFlags & CB_RESPONSE_OK)!=0);
    return CHANNEL_RC_OK;
}
static UINT clip_formats(CliprdrClientContext* c,const CLIPRDR_FORMAT_LIST* msg) {
    UINT32 chosen=0,files=0;
    for(UINT32 i=0;i<msg->numFormats;i++) {
        UINT32 id=msg->formats[i].formatId;
        const char* name=msg->formats[i].formatName;
        if(name && !strcmp(name,"FileGroupDescriptorW") && id>=0xC000) files=id;
        if(id==13) chosen=id; // CF_UNICODETEXT
        if(id==8 && !chosen) chosen=id;          // CF_DIB
    }
    CLIPRDR_FORMAT_LIST_RESPONSE ack={0};
    ack.common.msgType=CB_FORMAT_LIST_RESPONSE;
    ack.common.msgFlags=CB_RESPONSE_OK;
    UINT rc=c->ClientFormatListResponse(c,&ack);
    if(rc==CHANNEL_RC_OK) vk_clip_remote(c->custom,chosen,files);
    return rc;
}
static UINT clip_read(CliprdrClientContext* c,const CLIPRDR_FORMAT_DATA_REQUEST* msg) {
    return vk_clip_serve(c->custom,c,msg->requestedFormatId);
}
UINT vk_clip_reply(CliprdrClientContext* c,const BYTE* data,UINT32 len) {
    CLIPRDR_FORMAT_DATA_RESPONSE msg={0};
    msg.common.msgType=CB_FORMAT_DATA_RESPONSE;
    msg.common.msgFlags=data ? CB_RESPONSE_OK : CB_RESPONSE_FAIL;
    msg.common.dataLen=len;
    msg.requestedFormatData=data;
    return c->ClientFormatDataResponse(c,&msg);
}
static UINT clip_data(CliprdrClientContext* c,const CLIPRDR_FORMAT_DATA_RESPONSE* msg) {
    vk_clip_received(c->custom,msg->requestedFormatData,
                     (msg->common.msgFlags & CB_RESPONSE_OK) ? msg->common.dataLen : 0);
    return CHANNEL_RC_OK;
}
static UINT file_read(CliprdrClientContext* c,const CLIPRDR_FILE_CONTENTS_REQUEST* q) {
    UINT64 offset=((UINT64)q->nPositionHigh<<32)|q->nPositionLow;
    return vk_file_serve(c->custom,c,q->streamId,q->listIndex,q->dwFlags,offset,q->cbRequested);
}
UINT vk_file_reply(CliprdrClientContext* c,UINT32 stream,const BYTE* data,UINT32 len) {
    CLIPRDR_FILE_CONTENTS_RESPONSE r={0};
    r.common.msgType=CB_FILECONTENTS_RESPONSE;
    r.common.msgFlags=data ? CB_RESPONSE_OK : CB_RESPONSE_FAIL;
    r.streamId=stream;
    r.cbRequested=len;
    r.requestedData=data;
    return c->ClientFileContentsResponse(c,&r);
}
static UINT file_data(CliprdrClientContext* c,const CLIPRDR_FILE_CONTENTS_RESPONSE* r) {
    vk_file_received(c->custom,r->streamId,
                     (r->common.msgFlags & CB_RESPONSE_OK) ? r->requestedData : NULL,r->cbRequested);
    return CHANNEL_RC_OK;
}
int vk_file_request(Session* s,UINT32 stream,UINT32 index,UINT32 kind,UINT64 offset,UINT32 count) {
    CliprdrClientContext* c=s->clipboard;
    if(!c) return 0;
    CLIPRDR_FILE_CONTENTS_REQUEST q={0};
    q.common.msgType=CB_FILECONTENTS_REQUEST;
    q.streamId=stream;
    q.listIndex=index;
    q.dwFlags=kind;
    q.nPositionLow=(UINT32)offset;
    q.nPositionHigh=(UINT32)(offset>>32);
    q.cbRequested=count;
    return c->ClientFileContentsRequest(c,&q)==CHANNEL_RC_OK;
}
static void clip_attach(Session* s,CliprdrClientContext* c) {
    c->custom=s->owner;
    c->ServerCapabilities=clip_caps;
    c->MonitorReady=clip_ready;
    c->ServerFormatList=clip_formats;
    c->ServerFormatListResponse=clip_ack;
    c->ServerFormatDataRequest=clip_read;
    c->ServerFormatDataResponse=clip_data;
    c->ServerFileContentsRequest=file_read;
    c->ServerFileContentsResponse=file_data;
    s->clipboard=c;
}
// Called only by the RDP event pump, which owns channel attachment/detachment.
int vk_clip_send(Session* s,UINT32 format,int request) {
    CliprdrClientContext* c=s->clipboard;
    if(!c) return 0;
    if(request) {
        CLIPRDR_FORMAT_DATA_REQUEST q={0};
        q.common.msgType=CB_FORMAT_DATA_REQUEST;
        q.requestedFormatId=format;
        return c->ClientFormatDataRequest(c,&q)==CHANNEL_RC_OK;
    }
    CLIPRDR_FORMAT f={format,NULL};
    CLIPRDR_FORMAT_LIST list={0};
    list.common.msgType=CB_FORMAT_LIST;
    list.numFormats=format ? 1 : 0;
    list.formats=&f;
    CLIPRDR_FORMAT files[]={{VC_FILES,"FileGroupDescriptorW"},{VC_FILES+1,"FileContents"}};
    if(format==VC_FILES) {
        list.numFormats=2;
        list.formats=files;
    }
    return c->ClientFormatList(c,&list)==CHANNEL_RC_OK;
}
