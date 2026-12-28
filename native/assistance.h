// Inspect an encrypted invitation without a network connection or a saved profile.
// The borrowed connection XML is valid only for the duration of the callback.
#include <freerdp/assistance.h>
#include <winpr/wlog.h>

typedef int (*WVReadTicket)(void *,const char *,size_t);
int vk_invitation(const char *xml,const char *password,void *ctx,WVReadTicket readTicket) {
    if (!xml || !password || !password[0] || !readTicket || !ctx ||
        strlen(xml)>262144 || strlen(password)>128) return 0;
    // FreeRDP's XML diagnostics may include the rejected attribute. Keep this logger
    // quiet even on malformed private input. Do not change the root log level.
    wLog *log=WLog_Get("com.freerdp.common");
    if (!log) return 0;
    const DWORD previous=WLog_GetLogLevel(log);
    if (!WLog_SetLogLevel(log,WLOG_OFF)) return 0;
    rdpAssistanceFile *file=freerdp_assistance_file_new();
    rdpSettings *settings=freerdp_settings_new(0);
    int ok=0;
    if (!file || !settings) goto done;
    if (freerdp_assistance_parse_file_buffer(file,xml,strlen(xml)+1,password)<0 ||
        !freerdp_assistance_populate_settings_from_assistance_file(file,settings)) goto done;
    const char *id=freerdp_settings_get_string(settings,FreeRDP_RemoteAssistanceSessionId);
    // The caller passes only LHTICKET. This gives us Connection String 2 rather
    // than the legacy, possibly unrelated RCTICKET from the outer envelope.
    const char *ticket=freerdp_settings_get_string(settings,FreeRDP_RemoteAssistanceRCTicket);
    if (!id || !*id || !ticket || !*ticket) goto done;
    const size_t length=strlen(ticket);
    if (length<=262144) ok=readTicket(ctx,ticket,length);
done:
    freerdp_assistance_file_free(file);
    freerdp_settings_free(settings);
    (void)WLog_SetLogLevel(log,previous);
    return ok;
}
