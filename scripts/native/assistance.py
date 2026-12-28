"""Add verified Windows invitation framing and notifications to our pinned FreeRDP build.

One callback per RDP instance, no public layout change. A normal RDP client
never enters these branches. Keep this repeatable in incremental builds.
"""
from pathlib import Path

root = Path("src/freerdp-3.35.0")

def change(path, before, after):
    path = root / path
    code = path.read_text()
    if code.count(after) == 1:
        return
    if code.count(before) != 1:
        raise SystemExit(f"Unexpected FreeRDP source in {path}, check assistance hooks")
    path.write_text(code.replace(before, after))

change("libfreerdp/core/rdp.h", "struct rdp_rdp\n{", """struct rdp_rdp
{
    BOOL (*winvelaAssistance)(rdpContext*, UINT32, UINT32);""")

connection = "libfreerdp/core/connection.c"
anchor = "static BOOL rdp_client_send_client_info_and_change_state(rdpRdp* rdp)\n{\n\tWINPR_ASSERT(rdp);"
change(connection, anchor, """void winvela_set_assistance_handler(rdpContext* c, BOOL (*handler)(rdpContext*, UINT32, UINT32));
BOOL winvela_assistance_event(rdpContext* c, UINT32 event, UINT32 value);

void winvela_set_assistance_handler(rdpContext* c, BOOL (*handler)(rdpContext*, UINT32, UINT32))
{
    c->rdp->winvelaAssistance = handler;
}

BOOL winvela_assistance_event(rdpContext* c, UINT32 event, UINT32 value)
{
    if (!c || !c->rdp || !c->rdp->winvelaAssistance)
        return FALSE;
    return c->rdp->winvelaAssistance(c, event, value);
}

""" + anchor + """
    /* Both channel-join paths converge here before the security exchange
       and Client Info PDU (which holds the assistance session ID). */
    if (rdp->settings->RemoteAssistanceMode && !rdp->settings->RemoteShadowMode &&
        !winvela_assistance_event(rdp->context, 1, 0))
        return FALSE;""")

remdesk = "channels/remdesk/client/remdesk_main.c"
anchor = '#include "remdesk_common.h"'
change(remdesk, anchor, anchor + """

extern BOOL winvela_assistance_event(rdpContext*, UINT32, UINT32);
static BOOL winvela_invited(remdeskPlugin* p)
{
    return freerdp_settings_get_bool(p->rdpcontext->settings, FreeRDP_RemoteAssistanceMode) &&
           !freerdp_settings_get_bool(p->rdpcontext->settings, FreeRDP_RemoteShadowMode);
}""")
anchor = "remdesk->Version = versionMinor;"
change(remdesk, anchor, """if (winvela_invited(remdesk) && (versionMajor != 1 || versionMinor != 2))
        return ERROR_INVALID_DATA;
    """ + anchor)
anchor = "*pResult = result;"
change(remdesk, anchor, anchor + """
    if (winvela_invited(remdesk) && (header->DataLength != 8 ||
        !winvela_assistance_event(remdesk->rdpcontext, 3, result)))
        return ERROR_CONNECTION_REFUSED;""")
anchor = "case REMDESK_CTL_DISCONNECT:"
change(remdesk, anchor, anchor + """
            if (winvela_invited(remdesk))
            {
                (void)winvela_assistance_event(remdesk->rdpcontext, 4, 0);
                return ERROR_CONNECTION_ABORTED;
            }""")
# A transport failure can cause an implicit second connection before
# PostConnect. Invitation attempts must never retry or switch addresses.
anchor = "if (freerdp_get_last_error(instance->context) == FREERDP_ERROR_CONNECT_TRANSPORT_FAILED)\n\t\t\tstatus = freerdp_reconnect(instance);"
change("libfreerdp/core/freerdp.c", anchor, """if (!freerdp_settings_get_bool(instance->context->settings, FreeRDP_RemoteAssistanceMode) &&
            freerdp_get_last_error(instance->context) == FREERDP_ERROR_CONNECT_TRANSPORT_FAILED)
            status = freerdp_reconnect(instance);""")

# ConvertUtf8ToWCharAlloc counts code units before the NUL. Include the final
# UTF-16 NUL in both the size and payload of the v2 VERIFY_PASSWORD message.
# A conversion failure must not signal that the password was queued.
change(remdesk, "if (!expertBlobW)\n\t\tgoto out;", """if (!expertBlobW)
    {
        if (winvela_invited(remdesk))
            return CHANNEL_RC_NO_MEMORY;
        goto out;
    }""")
anchor = """cbExpertBlobW = cbExpertBlobW * sizeof(WCHAR);
	error =
	    remdesk_prepare_ctl_header(&(pdu.ctlHeader), REMDESK_CTL_VERIFY_PASSWORD, cbExpertBlobW);"""
change(remdesk, anchor, """if (winvela_invited(remdesk))
    {
        if (cbExpertBlobW >= UINT32_MAX / sizeof(WCHAR))
        {
            free(expertBlobW);
            return ERROR_INVALID_DATA;
        }
        cbExpertBlobW++;
    }
    """ + anchor)

# The Windows 11 helper sends VERIFY_PASSWORD first, with both NAME and PASS
# in the UTF-16 blob. Do not send the legacy binary stub as a separate PDU.
anchor = "if ((error = remdesk_send_ctl_expert_on_vista_pdu(remdesk)))"
change(remdesk, anchor, "if (!winvela_invited(remdesk) && (error = remdesk_send_ctl_expert_on_vista_pdu(remdesk)))")

# Windows counts the six characters of RC_CTL, excluding a trailing NUL.
# Keep the library header writer for every other PDU and connection.
anchor = """error = remdesk_write_ctl_header(s, &(pdu.ctlHeader));
		if (error)
		{
			Stream_Free(s, TRUE);
			goto out;
		}
		Stream_Write(s, expertBlobW, cbExpertBlobW);"""
change(remdesk, anchor, """if (winvela_invited(remdesk))
        {
            static const BYTE channel[] = { 'R',0,'C',0,'_',0,'C',0,'T',0,'L',0 };
            Stream_Write_UINT32(s, (UINT32)sizeof(channel));
            Stream_Write_UINT32(s, pdu.ctlHeader.ch.DataLength);
            Stream_Write(s, channel, sizeof(channel));
            Stream_Write_UINT32(s, pdu.ctlHeader.msgType);
        }
        else
            """ + anchor)

# MS-RDPEPS Appendix A, notes 1 and 9. Remote Assistance selects an RDP
# source with the 16-byte v1 PDU. FreeRDP defaults to the Hyper-V v2 layout.
nego = "libfreerdp/core/nego.c"
anchor = "cbSize = PRECONNECTION_PDU_V2_MIN_SIZE;"
change(nego, anchor, """const rdpContext* context = transport_get_context(nego->transport);
    const BOOL assistance = freerdp_settings_get_bool(context->settings, FreeRDP_RemoteAssistanceMode) &&
                            !freerdp_settings_get_bool(context->settings, FreeRDP_RemoteShadowMode);
    if (assistance && nego->PreconnectionBlob)
        return FALSE;
    cbSize = assistance ? PRECONNECTION_PDU_V1_SIZE : PRECONNECTION_PDU_V2_MIN_SIZE;""")
anchor = "Stream_Write_UINT32(s, PRECONNECTION_PDU_V2);"
change(nego, anchor, "Stream_Write_UINT32(s, assistance ? PRECONNECTION_PDU_V1 : PRECONNECTION_PDU_V2);")
anchor = "Stream_Write_UINT16(s, cchPCB);"
change(nego, anchor, "if (!assistance)\n        " + anchor)

# Signal successful queuing on the same channel worker that receives results.
anchor = "if ((error = remdesk_send_ctl_verify_password_pdu(remdesk)))"
change(remdesk, anchor, """if (winvela_invited(remdesk) && !winvela_assistance_event(remdesk->rdpcontext, 2, 0))
                    return ERROR_INVALID_DATA;
                error = remdesk_send_ctl_verify_password_pdu(remdesk);
                if (!error && winvela_invited(remdesk) &&
                    !winvela_assistance_event(remdesk->rdpcontext, 5, 0))
                    return ERROR_INVALID_DATA;
                if (error)""")

# MS-RA 3.15.5. Only hand the invited instance a complete channel 71
# command. Never route arbitrary virtual channel data to the UI.
anchor = '''else if (strcmp(header.ChannelName, "71") == 0)
	{
	}'''
change(remdesk, anchor, '''else if (strcmp(header.ChannelName, "71") == 0)
    {
        if (winvela_invited(remdesk) && remdesk->context && remdesk->context->custom)
        {
            typedef void (*ReceiveControl)(rdpContext*, const BYTE*, size_t);
            const size_t pos = Stream_GetPosition(s);
            const BYTE* packet = Stream_Buffer(s);
            if ((pos != 12 && pos != 14) || memcmp(packet + 8, "7\\0" "1\\0\\0\\0", pos - 8) ||
                header.DataLength != Stream_GetRemainingLength(s))
                return ERROR_INVALID_DATA;
            ReceiveControl receive = *(ReceiveControl*)remdesk->context->custom;
            receive(remdesk->rdpcontext, Stream_Pointer(s), header.DataLength);
        }
    }''')

anchor = 'static void remdesk_process_connect(WINPR_ATTR_UNUSED remdeskPlugin* remdesk)'
change(remdesk, anchor, r'''BOOL winvela_end_assistance_control(RemdeskClientContext* context);
BOOL winvela_end_assistance_control(RemdeskClientContext* context)
{
    remdeskPlugin* plugin = context ? context->handle : NULL;
    if (!plugin || !winvela_invited(plugin))
        return FALSE;
    static const char command[] = "<RCCOMMAND NAME=\"REMOTECTRLEND\"/>";
    wStream* s = Stream_New(NULL, 12 + 2 * sizeof(command));
    if (!s)
        return FALSE;
    Stream_Write_UINT32(s, 4);
    Stream_Write_UINT32(s, (UINT32)(2 * sizeof(command)));
    Stream_Write_UINT16(s, '7');
    Stream_Write_UINT16(s, '1');
    for (size_t i = 0; i < sizeof(command); i++)
        Stream_Write_UINT16(s, (UINT16)command[i]);
    Stream_SealLength(s);
    return remdesk_virtual_channel_write(plugin, s) == CHANNEL_RC_OK;
}

''' + anchor)
