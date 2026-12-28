// Only built into the localhost test peer. Exercise delayed rendering on Ctrl+V.
static UINT clip_test_formats(CliprdrServerContext* c,const CLIPRDR_FORMAT_LIST* list) {
    testPeerContext* peer=c->custom;
    UINT32 f=list->numFormats==1 ? list->formats[0].formatId : 0;
    if(list->numFormats==2 && c->streamFileClipEnabled && list->formats[0].formatName && list->formats[1].formatName &&
       !strcmp(list->formats[0].formatName,"FileGroupDescriptorW") &&
       !strcmp(list->formats[1].formatName,"FileContents")) f=list->formats[0].formatId;
    __atomic_store_n(&peer->clipFormat,f,__ATOMIC_RELEASE);
    CLIPRDR_FORMAT_LIST_RESPONSE ack={0};
    ack.common.msgType=CB_FORMAT_LIST_RESPONSE;
    ack.common.msgFlags=CB_RESPONSE_OK;
    return c->ServerFormatListResponse(c,&ack);
}
static UINT clip_test_announce(CliprdrServerContext* c,UINT32 id) {
    CLIPRDR_FORMAT fmt={id,NULL};
    CLIPRDR_FORMAT_LIST list={0};
    list.common.msgType=CB_FORMAT_LIST;
    list.numFormats=1;
    list.formats=&fmt;
    return c->ServerFormatList(c,&list);
}
#include "file_test.h"
static UINT clip_test_reply(CliprdrServerContext* c,const CLIPRDR_FORMAT_DATA_REQUEST* q) {
    static const UINT16 text[]={0x041e,0x041a,13,10,0xd83c,0xdf0d,0}; // ОК + newline + globe
    // bottom-up 1x2 24-bit DIB. Red above blue, padded scan lines.
    static const BYTE dib[48]={[0]=40,[4]=1,[8]=2,[12]=1,[14]=24,[20]=8,[40]=255,[46]=255};
    CLIPRDR_FORMAT_DATA_RESPONSE r={0};
    r.common.msgType=CB_FORMAT_DATA_RESPONSE;
    r.common.msgFlags=CB_RESPONSE_OK;
    if(q->requestedFormatId==0xcd09) return test_send_list(c);
    if(q->requestedFormatId==13) {r.requestedFormatData=(const BYTE*)text;r.common.dataLen=sizeof(text);}
    else if(q->requestedFormatId==8) {r.requestedFormatData=dib;r.common.dataLen=sizeof(dib);}
    else r.common.msgFlags=CB_RESPONSE_FAIL;
    return c->ServerFormatDataResponse(c,&r);
}
static UINT clip_test_received(CliprdrServerContext* c,const CLIPRDR_FORMAT_DATA_RESPONSE* r) {
    static const UINT16 expected[]={0x041c,0x0430,0x043a,13,10,9,0xd83c,0xdf0d,0}; // Мак
    const BYTE* p=r->requestedFormatData;
    if(!p || !(r->common.msgFlags&CB_RESPONSE_OK)) return ERROR_INVALID_DATA;
    if(r->common.dataLen==4+592) {
        const UINT16 name[]=u"Рабочий ПК.rdp";
        if(!memcmp(p+4+72,name,sizeof(name))) return test_ask_file(c,77,0);
        return test_huge_offer(c,p);
    }
    if(r->common.dataLen==4+592*4) return test_file_list(c,p);
    if(r->common.dataLen==sizeof(expected) && !memcmp(p,expected,sizeof(expected))) {
        fprintf(stderr,"verified clipboard unicode\n");
        return clip_test_announce(c,13);
    }
    if(r->common.dataLen==48 && p[0]==40 && p[4]==1 && p[8]==2 &&
       p[14]==32 && p[40]==255 && p[46]==255) {
        fprintf(stderr,"verified clipboard DIB\n");
        return clip_test_announce(c,8);
    }
    return ERROR_INVALID_DATA;
}
static BOOL clip_test_key(testPeerContext* peer,UINT16 flags,UINT8 code) {
    if(code==29) peer->ctrlHeld=!(flags & KBD_FLAGS_RELEASE);
    if(!peer->ctrlHeld || (flags & KBD_FLAGS_RELEASE)) return TRUE;
    if(code==46 && __atomic_load_n(&peer->fileTest,__ATOMIC_ACQUIRE))return test_announce_files(peer->testClip)==CHANNEL_RC_OK;
    if(code==46) return clip_test_announce(peer->testClip,13)==CHANNEL_RC_OK;
    if(code!=47) return TRUE;
    CLIPRDR_FORMAT_DATA_REQUEST q={0};
    q.common.msgType=CB_FORMAT_DATA_REQUEST;
    q.requestedFormatId=__atomic_load_n(&peer->clipFormat,__ATOMIC_ACQUIRE);
    if(!q.requestedFormatId) return TRUE;
    return peer->testClip->ServerFormatDataRequest(peer->testClip,&q)==CHANNEL_RC_OK;
}
static BOOL clip_test_start(testPeerContext* peer) {
    CliprdrServerContext* c=peer->testClip=cliprdr_server_context_new(peer->vcm);
    if(!c) return FALSE;
    c->custom=peer;
    c->rdpcontext=&peer->_p;
    c->useLongFormatNames=TRUE;
    c->streamFileClipEnabled=TRUE;
    c->fileClipNoFilePaths=TRUE;
    c->hasHugeFileSupport=TRUE;
    c->ClientFileContentsRequest=test_send_file;
    c->ClientFileContentsResponse=test_receive_file;
    c->ClientFormatList=clip_test_formats;
    c->ClientFormatDataResponse=clip_test_received;
    c->ClientFormatDataRequest=clip_test_reply;
    return c->Start(c)==CHANNEL_RC_OK;
}
