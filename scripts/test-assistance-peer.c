// This binary talks only to a locally generated FreeRDP test peer.
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <freerdp/client.h>
#include <winpr/sysinfo.h>
#include "../mac/Bridge.h"

static int frame(void* count,const uint8_t* bytes,uint32_t width,uint32_t height,uint32_t stride) {
    assert(bytes && width==1280 && height==800 && stride>=4*width);
    (*(int*)count)++;
    return 1;
}

static void control(void* v,const char* mode) {
    int rc=WV_RA_WATCHING;
    const UINT64 start=GetTickCount64();
    while(GetTickCount64()-start<100) assert(vk_view_step(v,NULL,NULL)==WV_RA_WATCHING);
    uint64_t view=vk_view_control(v);
    assert((view&255)==WV_RC_VIEW);
    assert(!vk_view_input(v,view,1,30,1,0));
    assert(vk_view_request(v,view) && !vk_view_request(v,view));
    assert(!vk_view_input(v,vk_view_control(v),0,0x800,234,125));
    uint64_t grant=0;
    while(GetTickCount64()-start<1350 && rc>=0) {
        rc=vk_view_step(v,NULL,NULL);
        uint64_t stamp=vk_view_control(v);
        if(rc<0) break;
        if((stamp&255)!=WV_RC_ACTIVE) {
            assert(!vk_view_input(v,stamp,1,30,1,0));
            continue;
        }
        if(!grant) {
            grant=stamp;
            const unsigned pointer[]={0x0800,0x9000,0x1000,0xa000,0x2000,0x0278};
            for(size_t i=0;i<sizeof(pointer)/sizeof(pointer[0]);i++)
                assert(vk_view_input(v,grant,0,pointer[i],234,125));
            assert(vk_view_input(v,grant,0,0x800,1280,800)); // outside the desktop
            assert(vk_view_input(v,grant,1,30,1,0));
            assert(vk_view_input(v,grant,1,30,0,0));
            if(!strcmp(mode,"rc-end")) {
                assert(vk_view_input(v,grant,1,42,1,0)); // Shift held during a drag
                assert(vk_view_input(v,grant,0,0x9000,234,125));
            }
            assert(vk_view_step(v,NULL,NULL)==WV_RA_WATCHING);
            if(!strcmp(mode,"rc-end")) {
                assert(vk_view_input(v,grant,1,30,1,0));
                vk_view_end(v);
                assert(!vk_view_input(v,grant,1,30,1,0));
            }
        }
    }
    const int phase=vk_view_control(v)&255;
    fprintf(stderr,"control %s grant %d phase %d session %d\n",mode,grant!=0,phase,rc);
    assert(!vk_view_input(v,grant,1,30,1,0));
    if(!strcmp(mode,"rc-drop")) {assert(!grant && rc<0);return;}
    if(!strcmp(mode,"rc-pause") || !strcmp(mode,"rc-disconnect")) {assert(grant && rc<0);return;}
    assert(rc==WV_RA_WATCHING);
    if(!strcmp(mode,"rc-end")) assert(grant && phase==WV_RC_VIEW);
    else if(!strcmp(mode,"rc-reject") || !strcmp(mode,"rc-deny")) assert(!grant && phase==WV_RC_REFUSED);
    else if(!strcmp(mode,"rc-malformed")) assert(!grant && phase==WV_RC_VIEW);
    else if(!strcmp(mode,"rc-late") || !strcmp(mode,"rc-silent") || !strcmp(mode,"rc-flags") || !strcmp(mode,"rc-foreign"))
        assert(!grant && phase==WV_RC_TIMEOUT && !vk_view_request(v,vk_view_control(v)));
    else assert(grant && phase==WV_RC_REVOKED);
}

int main(int argc,char** argv) {
    assert(argc==3);
    const char* mode=argv[1];
    const char* pin=argv[2];
    int frames=0,rc=0;
    const int waiting=!strcmp(mode,"wait") || !strcmp(mode,"password") ||
        !strcmp(mode,"other") || !strcmp(mode,"pending") || !strcmp(mode,"unconfirmed");
    const int revoke=!strcmp(mode,"revoke") || !strcmp(mode,"withdraw");
    WLog_SetLogLevel(WLog_GetRoot(),WLOG_OFF);
    assert(!vk_view_new("127.0.0.1",33968,1440550163,"fixture","stub","demo","SHA1:legacy",time(NULL)+300));
    assert(!vk_view_new("127.0.0.1",33968,1440550163,"fixture","stub","demo",pin,time(NULL)-1));
    void* v=vk_view_new("127.0.0.1",33968,!strcmp(mode,"windows")?0:1440550163,"fixture","e4=3CiFuM6h2qH","4X638PTVZTKZ",pin,time(NULL)+300);
    assert(v);
    assert(!vk_view_request(v,0) && !vk_view_input(v,WV_RC_ACTIVE,1,30,1,0));
    UINT64 start=GetTickCount64();
    while(rc>=0 && (!frames || revoke) && GetTickCount64()-start<3000) {
        rc=vk_view_step(v,&frames,frame);
        if(waiting && rc==WV_RA_WAITING && GetTickCount64()-start>800) break;
    }
    int want=WV_RA_WATCHING;
    if(revoke) want=WV_RA_CLOSED;
    if(!strcmp(mode,"key")) want=WV_RA_KEY;
    if(waiting) want=WV_RA_WAITING;
    if(!strcmp(mode,"deny")) want=WV_RA_DENIED;
    if(!strcmp(mode,"mismatch")) {want=WV_RA_PASSWORD;assert(vk_view_result(v)==61);}
    if(!strcmp(mode,"invalid")) {want=WV_RA_PASSWORD;assert(vk_view_result(v)==26);}
    if(!strcmp(mode,"expired")) want=WV_RA_EXPIRED;
    if(!strcmp(mode,"early") || !strcmp(mode,"earlygrant")) want=WV_RA_FAILED;
    fprintf(stderr,"assistance %s status %d expected %d frames %d\n",mode,rc,want,frames);
    if(!strncmp(mode,"rc-",3)) control(v,mode);
    vk_view_cancel(v);
    assert(vk_view_step(v,&frames,frame)<0);
    vk_view_free(v);
    return rc!=want || frames!=(want==WV_RA_WATCHING || revoke);
}
