// Loopback sample only. This does not run in the client and has no credentials.
// Simulate the two independent server channels after RDP activation.
static BOOL test_assistance_packet(freerdp_peer* client, UINT32 type, UINT32 value)
{
    const UINT16 channel=WTSChannelGetId(client,"remdesk");
    BYTE packet[]={14,0,0,0, 8,0,0,0, 'R',0,'C',0,'_',0,'C',0,'T',0,'L',0,0,0,
                   0,0,0,0, 0,0,0,0, 2,0,0,0};
    packet[22]=(BYTE)type;
    packet[26]=(BYTE)value;
    if(type==6) packet[4]=12;
    return channel && client->SendChannelData(client,channel,packet,8+14+packet[4]);
}

// Match a Windows 11 VERIFY_PASSWORD frame. The proof below comes from
// FreeRDP's public TestCommonAssistance connectionstr3 vector.
static BOOL test_assistance_message(freerdp_peer* client, UINT16 id, const BYTE* data,
                                    size_t n, size_t total, UINT32 type) {
    const BYTE prefix[]={'R',0,'C',0,'_',0,'C',0,'T',0,'L',0};
    return id==WTSChannelGetId(client,"remdesk") && n==total && n>24 &&
        winpr_Data_Get_UINT32(data)==sizeof(prefix) && winpr_Data_Get_UINT32(data+4)==n-20 &&
        !memcmp(data+8,prefix,sizeof(prefix)) && winpr_Data_Get_UINT32(data+20)==type;
}
// MS-RDPEMC 4.1.2 uses the same PDU for registration and later updates.
static BOOL participant_flags(freerdp_peer* client,BYTE participantId,BYTE flags) {
    const BYTE p[]={8,0,16,0, participantId,0,0,0, 0,0,0,0, flags,0,0,0};
    return client->SendChannelData(client,WTSChannelGetId(client,"encomsp"),p,sizeof(p));
}
static BOOL test_rc(freerdp_peer* client,const char* name) {
    char xml[120];
    int n=snprintf(xml,sizeof(xml),"<RCCOMMAND NAME=\"%s\"/>",name);
    if(n<0 || (size_t)n>=sizeof(xml)) return FALSE;
    BYTE b[252]={4,0,0,0, 0,0,0,0, '7',0,'1',0};
    b[4]=(BYTE)(2*(n+1));
    for(int i=0;i<n;i++) b[12+i*2]=(BYTE)xml[i];
    return client->SendChannelData(client,WTSChannelGetId(client,"remdesk"),b,12+b[4]);
}
static BOOL test_control_request(freerdp_peer* client,UINT16 id,const BYTE* data,
                                 size_t n,UINT32 flags,size_t total) {
    (void)flags;
    if(n!=total) return FALSE;
    if(id==WTSChannelGetId(client,"remdesk")) {
        const char end[]="<RCCOMMAND NAME=\"REMOTECTRLEND\"/>";
        if(n!=12+2*sizeof(end) || winpr_Data_Get_UINT32(data)!=4 ||
           winpr_Data_Get_UINT32(data+4)!=n-12 || memcmp(data+8,"7\0" "1\0",4)) return FALSE;
        for(size_t i=0;i<sizeof(end);i++)
            if(data[12+2*i]!=end[i] || data[13+2*i]!=0) return FALSE;
        fprintf(stderr,"verified end control\n");
        return TRUE;
    }
    const BYTE req[]={9,0,10,0,3,0,1,0,0,0};
    if(id!=WTSChannelGetId(client,"encomsp") || n!=sizeof(req) || memcmp(data,req,n)) return FALSE;
    fprintf(stderr,"verified control request\n");
    const char* mode=getenv("WINVELA_TEST_ASSISTANCE");
    if(!strcmp(mode,"rc-deny")) return test_rc(client,"DENIEDRC ");
    if(!strcmp(mode,"rc-reject")) return test_rc(client,"REJECTRC") && test_rc(client,"ACCEPTRC");
    if(!strcmp(mode,"rc-malformed")) return test_rc(client,"ACCEPTRC\" FILENAME=\"ACCEPTRC");
    if(!strcmp(mode,"rc-silent")) return TRUE;
    if(!strcmp(mode,"rc-late")) {Sleep(850);return test_rc(client,"ACCEPTRC");}
    if(!strcmp(mode,"rc-drop")) return FALSE;
    if(!strcmp(mode,"rc-foreign")) return participant_flags(client,2,2);
    if(!participant_flags(client,1,(!strcmp(mode,"rc-take") || !strcmp(mode,"rc-flags")) ? 3 : 2)) return FALSE;
    if(!strcmp(mode,"rc-flags")) return TRUE;
    if(!strcmp(mode,"rc-take") && !test_rc(client,"ACCEPTRC")) return FALSE;
    if(!strcmp(mode,"rc-end") || !strcmp(mode,"rc-ui")) return TRUE;
    Sleep(250);
    if(!strcmp(mode,"rc-disconnect")) return FALSE;
    if(!strcmp(mode,"rc-view")) return participant_flags(client,1,1);
    if(!strcmp(mode,"rc-pause")) {
        const BYTE pause[]={10,0,4,0};
        return client->SendChannelData(client,WTSChannelGetId(client,"encomsp"),pause,sizeof(pause));
    }
    return test_rc(client,!strcmp(mode,"rc-esc") ? "ESCRC" : "TAKECONTROL");
}
static BOOL test_assistance_verify(freerdp_peer* client,UINT16 id,const BYTE* data,
                                   size_t n,UINT32 flags,size_t total) {
    (void)flags;
    if(!test_assistance_message(client,id,data,n,total,8)) return FALSE;
    const char expected[]="12;NAME=Winvela69;PASS="
        "15200496AF33C6E01BBF4A15C9C1B871443F2E93A882352B24080655164E9D3B";
    if(n!=24+2*sizeof(expected)) return FALSE;
    for(size_t i=0;i<sizeof(expected);i++)
        if(data[24+2*i]!=expected[i] || data[25+2*i]!=0) return FALSE;
    fprintf(stderr,"verified assistance v2 exchange\n");
    const char* mode=getenv("WINVELA_TEST_ASSISTANCE");
    if(!strncmp(mode,"rc-",3)) {
        client->ReceiveChannelData=test_control_request;
        return test_rc(client,"ACCEPTRC") && participant_flags(client,1,1);
    }
    if (!strcmp(mode,"wait")) return TRUE;
    if (!strcmp(mode,"windows")) return participant_flags(client,1,1);
    if (!strcmp(mode,"pending")) return test_assistance_packet(client,2,35) &&
                                          participant_flags(client,1,1);
    if (!strcmp(mode,"unconfirmed")) return participant_flags(client,1,5);
    if (!strcmp(mode,"invalid")) return test_assistance_packet(client,2,26);
    if (!strcmp(mode,"mismatch")) return test_assistance_packet(client,2,61);
    if (!strcmp(mode,"expired")) return test_assistance_packet(client,2,27);
    if (!test_assistance_packet(client,2,!strcmp(mode,"deny") ? 41 : 0)) return FALSE;
    if (!strcmp(mode,"deny") || !strcmp(mode,"password")) return TRUE;
    const UINT16 channel=WTSChannelGetId(client,"encomsp");
    if (!strcmp(mode,"other")) return participant_flags(client,2,1);
    if (!strcmp(mode,"update") || !strcmp(mode,"withdraw")) {
        if(!participant_flags(client,1,1)) return FALSE;
        if(!strcmp(mode,"update")) return TRUE;
        Sleep(350);
        return participant_flags(client,1,0);
    }
    if(!participant_flags(client,1,5)) return FALSE;
    if (strcmp(mode,"revoke")) return TRUE;
    const BYTE remove[]={7,0,16,0, 1,0,0,0, 0,0,0,0, 0,0,0,0};
    Sleep(350);
    return client->SendChannelData(client,channel,remove,sizeof(remove));
}
static BOOL test_assistance_activated(freerdp_peer* client)
{
    const char* mode=getenv("WINVELA_TEST_ASSISTANCE");
    if (!mode) return TRUE;
    if(!WTSChannelGetId(client,"encomsp") || !WTSChannelGetId(client,"remdesk") ||
       WTSChannelGetId(client,"cliprdr") || WTSChannelGetId(client,"rdpdr") ||
       WTSChannelGetId(client,"rdpsnd") || WTSChannelGetId(client,"drdynvc")) return FALSE;
    fprintf(stderr,"verified assistance channel isolation\n");
    if (!strcmp(mode,"early")) return test_assistance_packet(client,2,0);
    if(strcmp(mode,"accept") && strcmp(mode,"revoke")) {
        if(!participant_flags(client,1,4)) return FALSE;
        if(!strcmp(mode,"earlygrant")) return participant_flags(client,1,1);
        if(!participant_flags(client,2,0)) return FALSE;
        Sleep(60);
    }
    client->ReceiveChannelData=test_assistance_verify;
    return test_assistance_packet(client,6,1);
}

// Read only the synthetic transport selector before the sample peer starts
// parsing X.224. The socket may be nonblocking even on localhost.
#include <poll.h>
#include <sys/socket.h>
static BOOL test_assistance_selector(freerdp_peer* client) {
    if(!strcmp(getenv("WINVELA_TEST_ASSISTANCE"),"windows")) return TRUE;
    BYTE buf[16];
    size_t offset=0;
    struct pollfd fd={client->sockfd,POLLIN,0};
    while(offset<sizeof(buf)) {
        if(poll(&fd,1,3000)<=0) return FALSE;
        ssize_t n=recv(fd.fd,buf+offset,sizeof(buf)-offset,0);
        if(n<=0) return FALSE;
        offset+=(size_t)n;
    }
    return winpr_Data_Get_UINT32(buf)==16 && winpr_Data_Get_UINT32(buf+4)==0 &&
           winpr_Data_Get_UINT32(buf+8)==1 && winpr_Data_Get_UINT32(buf+12)==1440550163;
}
