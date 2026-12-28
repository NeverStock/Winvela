// MS-RA 3.15.5. The display and control permissions have separate lifetimes.
// Only the session worker may write to the transport. The UI produces input,
// and either of the two channel threads may invalidate permission.
extern BOOL winvela_end_assistance_control(RemdeskClientContext*);
#ifndef WV_CONTROL_TIMEOUT_MS
#define WV_CONTROL_TIMEOUT_MS 60000
#endif

static unsigned phase(uint64_t state) {return (unsigned)(state&255);}
static bool transition(Viewer* v,uint64_t old,unsigned next) {
    uint_fast64_t expected=old;
    return atomic_compare_exchange_strong(&v->control,&expected,((old&~UINT64_C(255))+256)|next);
}
static bool watching(Viewer* v) {
    return !atomic_load(&v->cancel) && !atomic_load(&v->error) && atomic_load(&v->progress)==READY;
}
uint64_t vk_view_control(void* ptr) {
    Viewer* v=ptr;
    return watching(v) ? atomic_load(&v->control) : WV_RC_UNAVAILABLE;
}
bool vk_view_request(void* ptr,uint64_t stamp) {
    Viewer* v=ptr;
    if(!watching(v) || (phase(stamp)!=WV_RC_VIEW && phase(stamp)!=WV_RC_REFUSED &&
       phase(stamp)!=WV_RC_REVOKED) || !transition(v,stamp,WV_RC_QUEUED)) return false;
    SetEvent(v->wake);
    return true;
}
void vk_view_end(void* ptr) {
    Viewer* v=ptr;
    uint64_t state=atomic_load(&v->control);
    while(phase(state)==WV_RC_ACTIVE || phase(state)==WV_RC_PENDING || phase(state)==WV_RC_QUEUED) {
        if(transition(v,state,phase(state)==WV_RC_QUEUED ? WV_RC_VIEW : WV_RC_ENDING)) {
            SetEvent(v->wake);
            return;
        }
        state=atomic_load(&v->control);
    }
}
static void revoke_if_active(Viewer* v) {
    const uint64_t state=atomic_load(&v->control);
    if(phase(state)==WV_RC_ACTIVE || phase(state)==WV_RC_ENDING) transition(v,state,WV_RC_REVOKED);
}
static bool overdue(Viewer* v) {
    return GetTickCount64()-atomic_load(&v->requestedAt)>=WV_CONTROL_TIMEOUT_MS;
}

// An exact, bounded grammar for a single empty RCCOMMAND with NAME only.
// Never scan arbitrary XML, chat or a filename for an acceptance substring.
static const char* skip_space(const char* p) {return p+strspn(p," \t\r\n");}
static const char* command_name(const BYTE* data,size_t n,char buf[256]) {
    if(n>=2 && data[0]==0xff && data[1]==0xfe) {data+=2;n-=2;}
    const size_t step=(n>=2 && data[1]==0) ? 2 : 1;
    if(!n || n%step || n/step>=256) return NULL;
    for(size_t i=0;i<n;i+=step) {
        if((step==2 && data[i+1]) || data[i]>127 || (!data[i] && i+step<n)) return NULL;
        buf[i/step]=(char)data[i];
    }
    buf[n/step]=0;
    const char* p=skip_space(buf);
    if(strncmp(p,"<RCCOMMAND",10) || skip_space(p+10)==p+10) return NULL;
    p=skip_space(p+10);
    if(strncmp(p,"NAME",4)) return NULL;
    p=skip_space(p+4);
    if(*p!='=') return NULL;
    p=skip_space(p+1);
    if(*p!='"' && *p!='\'') return NULL;
    char* end=strchr(p+1,*p);
    if(!end) return NULL;
    *end=0;
    const char* tail=skip_space(end+1);
    if(strncmp(tail,"/>",2) || *skip_space(tail+2)) return NULL;
    return p+1;
}

static void control_received(rdpContext* c,const BYTE* data,size_t n) {
    Viewer* v=(Viewer*)c;
    const uint64_t state=atomic_load(&v->control);
    if(!watching(v) || (phase(state)!=WV_RC_PENDING && phase(state)!=WV_RC_ACTIVE &&
                        phase(state)!=WV_RC_ENDING)) return;
    char buf[256];
    const char* cmd=command_name(data,n,buf);
    if(cmd && !strcmp(cmd,"ACCEPTRC")) {
        if(phase(state)==WV_RC_PENDING && !overdue(v)) transition(v,state,WV_RC_ACTIVE);
    } else if(cmd && (!strcmp(cmd,"REJECTRC") || !strcmp(cmd,"DENIEDRC") || !strcmp(cmd,"DENIEDRC "))) {
        transition(v,state,WV_RC_REFUSED);
    } else if(cmd && (!strcmp(cmd,"ESCRC") || !strcmp(cmd,"TAKECONTROL") ||
                     !strcmp(cmd,"ABORTRC") || !strcmp(cmd,"REMOTECTRLEND"))) {
        transition(v,state,WV_RC_REVOKED);
    } else {
        // Unexpected control data must not leave input enabled.
        if(phase(state)==WV_RC_ENDING) transition(v,state,WV_RC_REVOKED);
        else transition(v,state,WV_RC_ENDING);
    }
    SetEvent(v->wake);
}

static bool granted(Viewer* v,uint64_t grant) {
    return phase(grant)==WV_RC_ACTIVE && grant==vk_view_control(v);
}
bool vk_view_input(void* ptr,uint64_t grant,uint32_t kind,uint32_t code,uint32_t x,uint32_t y) {
    Viewer* v=ptr;
    if(!granted(v,grant) || kind>2 || code>UINT16_MAX || x>UINT16_MAX || y>UINT16_MAX ||
       (kind==1 && (code>=512 || x>1 || y>1))) return false;
    const unsigned tail=atomic_load(&v->tail);
    const unsigned next=(tail+1)%INPUT_CAPACITY;
    if(next==atomic_load(&v->head)) {
        if(kind!=0 || code!=PTR_FLAGS_MOVE) vk_view_end(v);
        return false;
    }
    v->input[tail]=(ViewInput){grant,kind,code,x,y};
    atomic_store(&v->tail,next);
    SetEvent(v->wake);
    return true;
}

// Stop discards pending events. A previously sent key/button down still
// needs a matching release before the voluntary hand-back on channel 71.
static bool release_sent(Viewer* v,uint64_t ending) {
    rdpContext* c=(rdpContext*)v;
    for(unsigned button=PTR_FLAGS_BUTTON1;button<=PTR_FLAGS_BUTTON3;button<<=1) {
        if(!(v->heldButtons&button)) continue;
        if(vk_view_control(v)!=ending) return true;
        if(!freerdp_input_send_mouse_event(c->input,button,v->lastX,v->lastY)) return false;
    }
    for(unsigned key=0;key<512;key++) {
        if(!v->heldKeys[key]) continue;
        if(vk_view_control(v)!=ending) return true;
        if(!freerdp_input_send_keyboard_event_ex(c->input,FALSE,FALSE,key)) return false;
    }
    return true;
}

static bool service_control(Viewer* v) {
    uint64_t state=atomic_load(&v->control);
    if(phase(state)==WV_RC_QUEUED) {
        if(!v->participants || !v->sendLevel || !v->remdesk || !v->haveParticipant) {
            transition(v,state,WV_RC_UNAVAILABLE);
            return true;
        }
        ENCOMSP_CHANGE_PARTICIPANT_CONTROL_LEVEL_PDU request={0};
        memset(v->heldKeys,0,sizeof(v->heldKeys));
        v->heldButtons=0;
        request.Flags=ENCOMSP_REQUEST_VIEW|ENCOMSP_REQUEST_INTERACT;
        request.ParticipantId=v->participants->participantId;
        atomic_store(&v->requestedAt,GetTickCount64());
        if(watching(v) && atomic_load(&v->control)==state) {
            if(v->sendLevel(v->participants,&request)!=CHANNEL_RC_OK) return false;
            if(!transition(v,state,WV_RC_PENDING)) return false;
        }
    } else if(phase(state)==WV_RC_PENDING && overdue(v)) {
        // No request ID is echoed on channel 71. Do not match a late response
        // to a second request after a timeout.
        if(transition(v,state,WV_RC_TIMEOUT) && !winvela_end_assistance_control(v->remdesk)) return false;
    } else if(phase(state)==WV_RC_ENDING) {
        if(!release_sent(v,state)) return false;
        if(vk_view_control(v)!=state) return true;
        if(!winvela_end_assistance_control(v->remdesk)) return false;
        transition(v,state,WV_RC_VIEW);
    }
    rdpContext* c=(rdpContext*)v;
    unsigned head=atomic_load(&v->head);
    const unsigned tail=atomic_load(&v->tail);
    while(head!=tail) {
        const ViewInput e=v->input[head];
        head=(head+1)%INPUT_CAPACITY;
        atomic_store(&v->head,head);
        if(!granted(v,e.grant)) continue;
        if(e.kind==0) {
            if(!c->gdi || e.x>=(UINT32)c->gdi->width || e.y>=(UINT32)c->gdi->height) continue;
            if(!freerdp_input_send_mouse_event(c->input,e.code,e.x,e.y)) return false;
            v->lastX=e.x;v->lastY=e.y;
            const UINT16 button=e.code&(PTR_FLAGS_BUTTON1|PTR_FLAGS_BUTTON2|PTR_FLAGS_BUTTON3);
            if(e.code&PTR_FLAGS_DOWN) v->heldButtons|=button;
            else v->heldButtons&=~button;
        } else if(e.kind==2) {
            if(!freerdp_input_send_unicode_keyboard_event(c->input,0,e.code) ||
               !freerdp_input_send_unicode_keyboard_event(c->input,KBD_FLAGS_RELEASE,e.code)) return false;
        } else {
            if(!freerdp_input_send_keyboard_event_ex(c->input,e.x,e.y,e.code)) return false;
            v->heldKeys[e.code]=e.x!=0;
        }
    }
    return true;
}
