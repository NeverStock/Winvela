from pathlib import Path

def instrument_audio():
    folder=Path("src/freerdp-3.35.0/server/Sample")
    peer=folder/"sfreerdp.c"
    s=peer.read_text()
    if "verified playback=" not in s:
     marker='if (!sf_peer_audin_init(context))'
     assert marker in s
     s=s.replace(marker,'''if (getenv("WINVELA_AUDIO_PROBE")) {
        const BOOL mic=freerdp_settings_get_bool(context->_p.settings,FreeRDP_AudioCapture);
        const BOOL output=freerdp_settings_get_bool(context->_p.settings,FreeRDP_AudioPlayback);
        fprintf(stderr,"verified playback=%d microphone=%d\\n",output,mic);
        context->audin_open=mic;
    }
    '''+marker,1)
     peer.write_text(s)
    mic=folder/"sf_audin.c"
    s=mic.read_text()
    if "verified AUDIN" not in s:
     s=s.replace('WLog_WARN(TAG, "not implemented");','''if(getenv("WINVELA_AUDIO_PROBE")) {
        const BYTE expected[]={0x34,0x12,0x78,0x56};
        if(Stream_GetRemainingLength(data->Data)==441*4 &&
           !memcmp(Stream_ConstPointer(data->Data),expected,sizeof(expected)))
            fprintf(stderr,"verified AUDIN synthetic PCM\\n");
        else fprintf(stderr,"unexpected audio packet length %zu\\n",Stream_GetRemainingLength(data->Data));
        return CHANNEL_RC_OK;
    }
    WLog_WARN(TAG, "not implemented");''',1)
     s=s.replace('return audin_server_set_formats(context->audin, -1, nullptr);','''if(getenv("WINVELA_AUDIO_PROBE")) {
        const AUDIO_FORMAT pcm={1,2,44100,176400,4,16,0,NULL};
        return audin_server_set_formats(context->audin,1,&pcm);
    }
    return audin_server_set_formats(context->audin, -1, nullptr);''',1)
     mic.write_text(s)
    snd=folder/"sf_rdpsnd.c"
    s=snd.read_text()
    if "verified RDPSND" not in s:
     s=s.replace('static void sf_peer_rdpsnd_activated','''static UINT test_confirm(RdpsndServerContext* c,BYTE block,UINT16 ts){
    (void)c;(void)block;(void)ts;
    fprintf(stderr,"verified RDPSND confirmed\\n");
    return CHANNEL_RC_OK;
}
static void sf_peer_rdpsnd_activated''',1)
     s=s.replace('WLog_DBG(TAG, "RDPSND Activated");','''if (getenv("WINVELA_AUDIO_PROBE") &&
        freerdp_settings_get_bool(context->rdpcontext->settings,FreeRDP_AudioPlayback)) {
        static const INT16 silence[2*8820]={0};
        fprintf(stderr,"RDPSND activated count=%u\\n",context->num_client_formats);
        for(UINT16 i=0;i<context->num_client_formats;i++) {
            AUDIO_FORMAT* f=&context->client_formats[i];
            if(f->wFormatTag!=1 || f->wBitsPerSample!=16 || f->nChannels!=2 || f->nSamplesPerSec!=44100)continue;
            context->src_format=f;
            context->ConfirmBlock=test_confirm;
            if(context->SelectFormat(context,i)==CHANNEL_RC_OK &&
               context->SendSamples(context,silence,8820,1)==CHANNEL_RC_OK)
                fprintf(stderr,"silent output sent\\n");
            break;
        }
    }
    WLog_DBG(TAG, "RDPSND Activated");''',1)
     snd.write_text(s)
    s=peer.read_text()
    if "test audio replay" not in s:
        marker='if(tcontext->testClip && (code==29'
        assert marker in s
        s=s.replace(marker,'''if (getenv("WINVELA_AUDIO_PROBE") && code==0x25) {
        // test audio replay requested by the loopback client
        static const INT16 silence[2*8820]={0};
        if(!(flags & KBD_FLAGS_RELEASE) && tcontext->rdpsnd &&
           tcontext->rdpsnd->SendSamples(tcontext->rdpsnd,silence,8820,1)!=CHANNEL_RC_OK)
            return FALSE;
        return TRUE;
    }
    '''+marker,1)
        peer.write_text(s)
