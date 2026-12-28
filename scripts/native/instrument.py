from pathlib import Path
src=Path("src/freerdp-3.35.0/server/Sample/sfreerdp.c")
s=src.read_text()
if "WINVELA_TEST_NLA" not in s:
 s=s.replace("if (!freerdp_settings_set_bool(settings, FreeRDP_NlaSecurity, FALSE))",'''if (getenv("WINVELA_TEST_NLA") && !freerdp_settings_set_string(settings,FreeRDP_NtlmSamFile,"test.sam"))
        goto fail;
    if (!freerdp_settings_set_bool(settings, FreeRDP_NlaSecurity, getenv("WINVELA_TEST_NLA") != NULL))''')
 for name,cond in [('keyboard','code == 0x1e'),('unicode_keyboard','code == 0x430'),('mouse','x == 234 && y == 125')]:
  i=s.index('{',s.index('static BOOL tf_peer_'+name+'_event('))
  s=s[:i+1]+'\n    if ('+cond+') fprintf(stderr,"verified '+name+'\\n");'+s[i+1:]
 src.write_text(s)
# Inspect the received values after the RDP client core data has crossed the wire.
if "verified display" not in s:
 start=s.index("static BOOL tf_peer_post_connect(")
 marker="\tWINPR_ASSERT(settings);"
 offset=s.index(marker,start)+len(marker)
 report=r'''
    fprintf(stderr, "verified display %ux%u scale=%u device=%u mm=%ux%u\n",
        freerdp_settings_get_uint32(settings,FreeRDP_DesktopWidth),
        freerdp_settings_get_uint32(settings,FreeRDP_DesktopHeight),
        freerdp_settings_get_uint32(settings,FreeRDP_DesktopScaleFactor),
        freerdp_settings_get_uint32(settings,FreeRDP_DeviceScaleFactor),
        freerdp_settings_get_uint32(settings,FreeRDP_DesktopPhysicalWidth),
        freerdp_settings_get_uint32(settings,FreeRDP_DesktopPhysicalHeight));
'''
 src.write_text(s[:offset]+report+s[offset:])

# Standalone FreeRDP loopback test only. Queue layout notifications on the
# peer's worker so it never changes the codec in a channel callback.
h=src.with_suffix('.h')
header=h.read_text()
if 'displayChanged' not in header:
 header=header.replace('#include <freerdp/listener.h>','#include <freerdp/listener.h>\n#include <freerdp/channels/disp.h>\n#include <freerdp/server/disp.h>')
 header=header.replace('rdpContext _p;', '''rdpContext _p;
    HANDLE displayChanged;
    DispServerContext* display;
    volatile LONG requestedLayout;''')
 h.write_text(header)
s=src.read_text()
if 'test_layout_received' not in s:
 callback=r'''
static UINT test_layout_received(DispServerContext* disp, const DISPLAY_CONTROL_MONITOR_LAYOUT_PDU* pdu)
{
    if (pdu->NumMonitors!=1) return ERROR_INVALID_DATA;
    const DISPLAY_CONTROL_MONITOR_LAYOUT* m=pdu->Monitors;
    testPeerContext* peer=disp->custom;
    fprintf(stderr,"verified layout %ux%u scale=%u device=%u\n",
            m->Width,m->Height,m->DesktopScaleFactor,m->DeviceScaleFactor);
    __atomic_store_n(&peer->requestedLayout,(LONG)((m->Width<<16)|m->Height),__ATOMIC_RELEASE);
    (void)SetEvent(peer->displayChanged);
    return CHANNEL_RC_OK;
}

'''
 pos=s.index('static void test_peer_context_free(')
 s=s[:pos]+callback+s[pos:]
 s=s.replace('winpr_image_free(context->image, TRUE);','''disp_server_context_free(context->display);
        if(context->displayChanged) (void)CloseHandle(context->displayChanged);
        winpr_image_free(context->image, TRUE);''',1)
 s=s.replace('context->vcm = WTSOpenServerA((LPSTR)client->context);','''context->vcm = WTSOpenServerA((LPSTR)client->context);
    context->displayChanged=CreateEvent(NULL,FALSE,FALSE,NULL);
    if(!context->displayChanged) goto fail;''',1)
 s=s.replace('handles[count++] = channelHandle;', 'handles[count++] = channelHandle;\n        handles[count++] = context->displayChanged;',1)
 s=s.replace('/* Here is the correct state to start dynamic virtual channels */','''if (!context->display && !getenv("WINVELA_NO_DISP")) {
                        DispServerContext* disp=disp_server_context_new(context->vcm);
                        if (!disp) goto fail;
                        context->display=disp;
                        disp->custom=context;
                        disp->rdpcontext=client->context;
                        disp->MaxNumMonitors=1;
                        disp->MaxMonitorAreaFactorA=4096;
                        disp->MaxMonitorAreaFactorB=4096;
                        disp->DispMonitorLayout=test_layout_received;
                        if(disp->Open(disp)!=CHANNEL_RC_OK) goto fail;
                    }
                    if(context->activated){
                        const UINT32 dim=(UINT32)__atomic_exchange_n(&context->requestedLayout,0,__ATOMIC_ACQ_REL);
                        if(dim){
                            UINT32 w=dim>>16,h=dim&0xffff;
                            rdpSettings* cfg=client->context->settings;
                            if(!freerdp_settings_set_uint32(cfg,FreeRDP_DesktopWidth,w) ||
                               !freerdp_settings_set_uint32(cfg,FreeRDP_DesktopHeight,h) ||
                               !rfx_context_reset(context->rfx_context,w,h)) goto fail;
                            context->activated=FALSE;
                            if(!client->context->update->DesktopResize(client->context->update->context)) goto fail;
                        }
                    }''',1)
 assert 'disp->Open(disp)' in s and 'handles[count++] = context->displayChanged' in s
 src.write_text(s)

# In the sample's TCP-only mode, sf_udp_check_channels auto-opens drdynvc
# before activation. Use the same activation gate for both transports, or
# the Display Control capability exchange never completes in the TCP test.
s=src.read_text()
gate='WTSVirtualChannelManagerCheckFileDescriptorEx(context->vcm, context->activated)'
s=s.replace('sf_udp_check_channels(context->vcm, info->udp, context->activated)',gate)
assert gate in s
src.write_text(s)

# Exercise CLIPRDR only with the isolated pasteboard of the preview app.
src.with_name("clip_test.h").write_text(Path("clip_test.h").read_text())
src.with_name("file_test.h").write_text(Path("file_test.h").read_text())
header=h.read_text()
if 'testClip' not in header:
 header=header.replace('#include <freerdp/server/disp.h>', '#include <freerdp/server/disp.h>\n#include <freerdp/server/cliprdr.h>')
 header=header.replace('HANDLE displayChanged;', '''CliprdrServerContext* testClip;
    UINT32 clipFormat;
    BOOL ctrlHeld;
    HANDLE displayChanged;''')
 h.write_text(header)
if "UINT32 fileTest;" not in header:
 header=header.replace("UINT32 clipFormat;", "UINT32 clipFormat;\n    UINT32 fileTest;")
 h.write_text(header)
s=src.read_text()
if 'clip_test.h' not in s:
 s=s.replace('static UINT test_layout_received(', '#include "clip_test.h"\nstatic UINT test_layout_received(',1)
 s=s.replace('disp_server_context_free(context->display);','''if(context->testClip) {
            (void)context->testClip->Stop(context->testClip);
            cliprdr_server_context_free(context->testClip);
        }
        disp_server_context_free(context->display);''',1)
 s=s.replace('if (!context->display && !getenv(','''if (!context->testClip && getenv("WINVELA_TEST_CLIP") && !clip_test_start(context)) goto fail;
                    if (!context->display && !getenv(''',1)
 i=s.index('WINPR_ASSERT(tcontext);',s.index('static BOOL tf_peer_keyboard_event('))+len('WINPR_ASSERT(tcontext);')
 s=s[:i]+'''
    if(tcontext->testClip && (code==29 || code==46 || code==47))
        return clip_test_key(tcontext,flags,code);
'''+s[i:]
 assert 'clip_test_start(context)' in s
 src.write_text(s)

# Confirm that the focused Mac window sent the shortcut across RDP.
if 'verified Ctrl+F' not in s:
 i=s.index('WINPR_ASSERT(tcontext);',s.index('static BOOL tf_peer_keyboard_event('))+len('WINPR_ASSERT(tcontext);')
 s=s[:i]+r'''
    if (tcontext->testClip && tcontext->ctrlHeld && code == RDP_SCANCODE_KEY_F)
        fprintf(stderr, "verified Ctrl+F %s\n", (flags & KBD_FLAGS_RELEASE) ? "up" : "down");
'''+s[i:]
 src.write_text(s)

# A real pair of RDP mouse button releases drives the test context menu.
header=h.read_text()
if "BOOL clipboardMenu;" not in header:
 h.write_text(header.replace("UINT32 fileTest;", "UINT32 fileTest;\n    BOOL clipboardMenu;"))
s=src.read_text()
if 'clip_test_mouse(' not in s:
 i=s.index('WINPR_ASSERT(input->context);',s.index('static BOOL tf_peer_mouse_event('))+len('WINPR_ASSERT(input->context);')
 s=s[:i]+"""
    if (!clip_test_mouse((testPeerContext*)input->context,flags)) return FALSE;
"""+s[i:]
 src.write_text(s)

# Optional audio exercise on the loopback peer. Never play a tone or record
# physical input. Force plain stereo PCM and look for the test device's packet.
from audio_peer import instrument_audio
instrument_audio()

# Enable simulation of a consenting or refusing Windows participant only on
# the loopback-only test server. No service is installed.
assistance = Path("src/freerdp-3.35.0/server/Sample/sfreerdp.c")
probe = assistance.read_text()
if "assistance pointer" not in probe:
    for name, report in [
        ("mouse", r'fprintf(stderr,"assistance pointer %04x %u %u\n",flags,x,y);'),
        ("keyboard", r'fprintf(stderr,"assistance key %u %s\n",code,(flags & KBD_FLAGS_RELEASE) ? "up":"down");'),
    ]:
        i=probe.index("{",probe.index("static BOOL tf_peer_"+name+"_event("))+1
        probe=probe[:i]+'\n    if (getenv("WINVELA_TEST_ASSISTANCE")) '+report+probe[i:]
    assistance.write_text(probe)
if "test_assistance_activated" not in probe:
    start = "WINPR_ATTR_NODISCARD\nstatic BOOL tf_peer_activate(freerdp_peer* client)"
    assert probe.count(start)==1 and probe.count("context->activated = TRUE;")==1
    probe=probe.replace(start,'#include "../../../../assistance_peer.h"\n'+start)
    probe=probe.replace("context->activated = TRUE;","context->activated = TRUE;\n    if (!test_assistance_activated(client)) return FALSE;")
    probe=probe.replace("if (WTSVirtualChannelManagerIsChannelJoined(context->vcm, ENCOMSP_SVC_CHANNEL_NAME))",
                        'if (!getenv("WINVELA_TEST_ASSISTANCE") && WTSVirtualChannelManagerIsChannelJoined(context->vcm, ENCOMSP_SVC_CHANNEL_NAME))')
    assistance.write_text(probe)
probe = assistance.read_text()
if "client->local = FALSE; /* Keep test encryption */" not in probe:
    anchor = "rc = client->Initialize(client);"
    assert probe.count(anchor)==1
    assistance.write_text(probe.replace(anchor, 'if (getenv("WINVELA_TEST_ASSISTANCE")) client->local = FALSE; /* Keep test encryption */\n    '+anchor))

probe = assistance.read_text()
if "test_assistance_selector" not in probe:
    anchor = "if (!test_peer_init(client))"
    assert probe.count(anchor)==1
    assistance.write_text(probe.replace(anchor, 'if ((getenv("WINVELA_TEST_ASSISTANCE") && !test_assistance_selector(client)) || !test_peer_init(client))'))
