// Local peer with deliberately different registration IDs and short range replies.
#define TEST_FILE_BYTES 650123u
// Exercise the high DWORD on both sides. Only the opt-in large file test
// downloads a full 4 GiB + 37 bytes. For uploads the peer reads a tail range.
#define TEST_HUGE_SIZE (((UINT64)1<<32)+37)
static UINT test_huge_offer(CliprdrServerContext* c,const BYTE* p) {
    const UINT16 name[]=u"large.bin";
    UINT32 high=0,low=0;
    memcpy(&high,p+4+64,4);
    memcpy(&low,p+4+68,4);
    if(!c->hasHugeFileSupport || *p!=1 || memcmp(p+4+72,name,sizeof(name)) ||
       high!=1 || low!=37) return ERROR_INVALID_DATA;
    CLIPRDR_FILE_CONTENTS_REQUEST q={0};
    q.common.msgType=CB_FILECONTENTS_REQUEST;
    q.streamId=99;
    q.dwFlags=FILECONTENTS_RANGE;
    q.nPositionHigh=1;
    q.nPositionLow=33;
    q.cbRequested=4;
    return c->ServerFileContentsRequest(c,&q);
}
static UINT test_huge_list(CliprdrServerContext* c) {
    Sleep(5300); // Delayed file list outlives the initial Copy gesture.
    BYTE data[4+592]={1};
    const UINT16 name[]=u"received.bin";
    data[4]=68;data[4+36]=128;data[4+64]=1;data[4+68]=37;
    memcpy(data+4+72,name,sizeof(name));
    CLIPRDR_FORMAT_DATA_RESPONSE r={0};
    r.common.msgType=CB_FORMAT_DATA_RESPONSE;
    r.common.msgFlags=CB_RESPONSE_OK;
    r.requestedFormatData=data;
    r.common.dataLen=sizeof(data);
    return c->ServerFormatDataResponse(c,&r);
}
static UINT test_huge_response(CliprdrServerContext* c,const CLIPRDR_FILE_CONTENTS_REQUEST* q) {
    static const BYTE zeros[512*1024]={0};
    static const BYTE tail[37]={[33]='T',[34]='A',[35]='I',[36]='L'};
    UINT64 off=((UINT64)q->nPositionHigh<<32)|q->nPositionLow;
    if(q->listIndex!=0 || q->dwFlags!=FILECONTENTS_RANGE || q->cbRequested>sizeof(zeros) ||
       off>TEST_HUGE_SIZE || q->cbRequested>TEST_HUGE_SIZE-off) return ERROR_INVALID_DATA;
    if(q->nPositionHigh && (q->nPositionLow || q->cbRequested!=sizeof(tail)))return ERROR_INVALID_DATA;
    CLIPRDR_FILE_CONTENTS_RESPONSE r={0};
    r.common.msgType=CB_FILECONTENTS_RESPONSE;
    r.common.msgFlags=CB_RESPONSE_OK;
    r.streamId=q->streamId;
    r.requestedData=q->nPositionHigh ? tail : zeros;
    r.cbRequested=q->cbRequested;
    if((off%((UINT64)1<<29))==0)fprintf(stderr,"test download offset %llu\n",(unsigned long long)off);
    if(q->nPositionHigh)fprintf(stderr,"verified file high download offset\n");
    return c->ServerFileContentsResponse(c,&r);
}
static UINT test_announce_files(CliprdrServerContext* c) {
    CLIPRDR_FORMAT formats[]={{13,NULL},{0xcd08,"FileContents"},{0xcd09,"FileGroupDescriptorW"}};
    CLIPRDR_FORMAT_LIST list={0};
    list.common.msgType=CB_FORMAT_LIST;
    list.numFormats=3;
    list.formats=formats;
    return c->ServerFormatList(c,&list);
}
// An inert UTF-16LE settings file, with no credentials or target address.
static const UINT16 menu_file[]={0xfeff,'s','e','s','s','i','o','n',' ', 'b','p','p',':','i',':','3','2',13,10};
static BOOL clip_test_mouse(testPeerContext* peer, UINT16 flags) {
    if (!peer->testClip || (flags & PTR_FLAGS_DOWN)) return TRUE;
    if (flags & PTR_FLAGS_BUTTON2) peer->clipboardMenu=TRUE;
    if ((flags & PTR_FLAGS_BUTTON1) && peer->clipboardMenu) {
        peer->clipboardMenu=FALSE;
        __atomic_store_n(&peer->fileTest,3,__ATOMIC_RELEASE);
        fprintf(stderr,"verified RDP menu selection\n");
        return test_announce_files(peer->testClip)==CHANNEL_RC_OK;
    }
    return TRUE;
}
static UINT test_send_list(CliprdrServerContext* c) {
    testPeerContext* peer=c->custom;
    if(__atomic_load_n(&peer->fileTest,__ATOMIC_ACQUIRE)==2)return test_huge_list(c);
    if (__atomic_load_n(&peer->fileTest,__ATOMIC_ACQUIRE)==3) {
        const UINT16 name[]=u"Рабочий ПК.rdp";
        BYTE one[4+592]={1};
        one[4]=68;
        one[4+36]=128;
        one[4+68]=sizeof(menu_file);
        memcpy(one+4+72,name,sizeof(name));
        CLIPRDR_FORMAT_DATA_RESPONSE r={0};
        r.common.msgType=CB_FORMAT_DATA_RESPONSE;
        r.common.msgFlags=CB_RESPONSE_OK;
        r.requestedFormatData=one;
        r.common.dataLen=sizeof(one);
        return c->ServerFormatDataResponse(c,&r);
    }
    BYTE data[4+592*5]={5};
    const UINT16 names[][28]={u"Вход",u"Вход\\Папка",u"Вход\\Папка\\данные.bin",u"Вход\\Пусто",u"ноль.txt"};
    for(size_t i=0;i<5;i++) {
        BYTE* p=data+4+592*i;
        p[0]=(i==2) ? 4 : 68; // omit the size of the long file
        p[36]=(i==2 || i==4) ? 128 : 16;
        memcpy(p+72,names[i],sizeof(names[i]));
    }
    CLIPRDR_FORMAT_DATA_RESPONSE r={0};
    r.common.msgType=CB_FORMAT_DATA_RESPONSE;
    r.common.msgFlags=CB_RESPONSE_OK;
    r.requestedFormatData=data;
    r.common.dataLen=sizeof(data);
    return c->ServerFormatDataResponse(c,&r);
}
static UINT test_send_file(CliprdrServerContext* c,const CLIPRDR_FILE_CONTENTS_REQUEST* q){
    testPeerContext* peer=c->custom;
    if(__atomic_load_n(&peer->fileTest,__ATOMIC_ACQUIRE)==2)return test_huge_response(c,q);
    BYTE data[131072]={0};
    const UINT64 size=TEST_FILE_BYTES;
    CLIPRDR_FILE_CONTENTS_RESPONSE r={0};
    r.common.msgType=CB_FILECONTENTS_RESPONSE;
    r.common.msgFlags=CB_RESPONSE_OK;
    r.streamId=q->streamId;
    r.requestedData=data;
    if (__atomic_load_n(&peer->fileTest,__ATOMIC_ACQUIRE)==3) {
        if (q->listIndex || q->dwFlags!=FILECONTENTS_RANGE || q->nPositionHigh ||
            q->nPositionLow || q->cbRequested!=sizeof(menu_file)) return ERROR_INVALID_DATA;
        r.cbRequested=sizeof(menu_file);
        r.requestedData=(const BYTE*)menu_file;
        __atomic_store_n(&peer->fileTest,1,__ATOMIC_RELEASE);
        fprintf(stderr,"verified RDP menu file data\n");
        return c->ServerFileContentsResponse(c,&r);
    }
    if(q->listIndex!=2 || q->nPositionHigh || q->nPositionLow>=size) return ERROR_INVALID_DATA;
    if(q->dwFlags==FILECONTENTS_SIZE) {
        r.cbRequested=8;
        memcpy(data,&size,8);
    } else if(q->dwFlags==FILECONTENTS_RANGE && q->cbRequested<=size-q->nPositionLow) {
        if(q->nPositionLow==0) Sleep(350); // observable transfer, also allow cancellation
        if(q->nPositionLow==131072) Sleep(300);
        r.cbRequested=q->cbRequested>sizeof(data) ? sizeof(data) : q->cbRequested;
        for(UINT32 i=0;i<r.cbRequested;i++) data[i]=(q->nPositionLow+i)%251;
        if(q->nPositionLow+r.cbRequested==size) fprintf(stderr,"verified file download\n");
    } else return ERROR_INVALID_DATA;
    return c->ServerFileContentsResponse(c,&r);
}
static UINT test_ask_file(CliprdrServerContext* c,UINT32 stream,UINT32 offset){
    CLIPRDR_FILE_CONTENTS_REQUEST q={0};
    q.common.msgType=CB_FILECONTENTS_REQUEST;
    q.streamId=stream;
    q.listIndex=0;
    q.dwFlags=stream==9 ? FILECONTENTS_SIZE : FILECONTENTS_RANGE;
    q.nPositionLow=offset;
    q.cbRequested=stream==9 ? 8 : 300000;
    return c->ServerFileContentsRequest(c,&q);
}
static UINT test_receive_file(CliprdrServerContext* c,const CLIPRDR_FILE_CONTENTS_RESPONSE* r){
    const UINT64 size=TEST_FILE_BYTES;
    if(!(r->common.msgFlags&CB_RESPONSE_OK) || !r->requestedData) return ERROR_INVALID_DATA;
    if(r->streamId==77) {
        if(r->cbRequested!=sizeof(menu_file) || memcmp(r->requestedData,menu_file,sizeof(menu_file)))return ERROR_INVALID_DATA;
        fprintf(stderr,"verified file relayed between desktops\n");
        return clip_test_announce(c,13);
    }
    if(r->streamId==99) {
        if(r->cbRequested!=4 || memcmp(r->requestedData,"TAIL",4))return ERROR_INVALID_DATA;
        testPeerContext* p=c->custom;
        __atomic_store_n(&p->fileTest,2,__ATOMIC_RELEASE);
        fprintf(stderr,"verified file high upload offset\n");
        return clip_test_announce(c,13);
    }
    if(r->streamId==9){
        if(r->cbRequested!=8 || memcmp(r->requestedData,&size,8)) return ERROR_INVALID_DATA;
        return test_ask_file(c,10,0);
    }
    UINT32 offset=(r->streamId-10)*300000;
    if(r->cbRequested!=((offset+300000>size) ? size-offset : 300000)) return ERROR_INVALID_DATA;
    for(UINT32 i=0;i<r->cbRequested;i++) if(r->requestedData[i]!=(offset+i)%251) return ERROR_INVALID_DATA;
    Sleep(320);
    if(offset+r->cbRequested<size) return test_ask_file(c,r->streamId+1,offset+r->cbRequested);
    testPeerContext* peer=c->custom;
    __atomic_store_n(&peer->fileTest,1,__ATOMIC_RELEASE);
    fprintf(stderr,"verified file upload\n");
    return clip_test_announce(c,13);
}
static UINT test_file_list(CliprdrServerContext* c,const BYTE* p){
    const UINT16 file[]=u"alpha.bin", folder[]=u"Folder", child[]=u"Folder\\ф.txt", empty[]=u"Folder\\Empty";
    const BYTE *a=p+4, *b=a+592,*x=b+592,*y=x+592;
    const UINT32 size=TEST_FILE_BYTES;
    if(p[0]!=4 || memcmp(a+72,file,sizeof(file)) || memcmp(a+68,&size,4) ||
       memcmp(b+72,folder,sizeof(folder)) || !(b[36]&16))return ERROR_INVALID_DATA;
    if(x[36]&16){const BYTE* t=x;x=y;y=t;}
    if(!(y[36]&16) || memcmp(x+72,child,sizeof(child)) || memcmp(y+72,empty,sizeof(empty)))return ERROR_INVALID_DATA;
    return test_ask_file(c,9,0);
}
