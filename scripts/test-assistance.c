// The fixtures ship with our pinned FreeRDP source. Do not print invitation data.
#include "TestCommonAssistance.c"
#include <freerdp/config.h>
#include <freerdp/client.h>
#if !defined(CHANNEL_REMDESK_CLIENT) || !defined(CHANNEL_ENCOMSP_CLIENT)
#error "This experiment needs both assistance channels"
#endif

static BOOL check(const char *xml, const char *password, UINT32 expected)
{
    rdpAssistanceFile *file=freerdp_assistance_file_new();
    rdpSettings *settings=freerdp_settings_new(0);
    BOOL ok=FALSE;
    if (!file || !settings) goto done;
    const int rc=freerdp_assistance_parse_file_buffer(file,xml,strlen(xml)+1,password);
    if (!expected) { ok=rc<0; goto done; }
    if (rc<0 || !freerdp_assistance_populate_settings_from_assistance_file(file,settings)) goto done;
    if (!freerdp_settings_get_bool(settings,FreeRDP_RemoteAssistanceMode) ||
        freerdp_settings_get_bool(settings,FreeRDP_RemoteAssistanceRequestControl) ||
        !freerdp_settings_get_string(settings,FreeRDP_RemoteAssistanceSessionId) ||
        !freerdp_settings_get_string(settings,FreeRDP_RemoteAssistancePassStub) ||
        !freerdp_settings_get_string(settings,FreeRDP_RemoteAssistanceRCTicket) ||
        freerdp_settings_get_uint32(settings,FreeRDP_TargetNetAddressCount)!=expected) goto done;
    for (UINT32 i=0;i<expected;i++) {
        const char *host=freerdp_settings_get_pointer_array(settings,FreeRDP_TargetNetAddresses,i);
        const UINT32 *port=freerdp_settings_get_pointer_array(settings,FreeRDP_TargetNetPorts,i);
        if (!host || !host[0] || !port || !*port || *port>65535) goto done;
    }
    ok=TRUE;
done:
    freerdp_assistance_file_free(file);
    freerdp_settings_free(settings);
    return ok;
}

const char *wv_example(int n,int password)
{
    if (n==1) return password ? TEST_MSRC_INCIDENT_PASSWORD_TYPE2 : TEST_MSRC_INCIDENT_FILE_TYPE2;
    if (n==2) return password ? connectionpwd3 : connectionstr3;
    return NULL;
}
#include "../native/assistance.h"
int wv_check_fixtures(void)
{
    WLog_SetLogLevel(WLog_GetRoot(),WLOG_OFF);
    if (!winpr_InitializeSSL(WINPR_SSL_INIT_DEFAULT)) return 1;
    if (!check(TEST_MSRC_INCIDENT_FILE_TYPE1,TEST_MSRC_INCIDENT_PASSWORD_TYPE1,2)) return 2;
    if (!check(TEST_MSRC_INCIDENT_FILE_TYPE2,TEST_MSRC_INCIDENT_PASSWORD_TYPE2,4)) return 3;
    if (!check(connectionstr3,connectionpwd3,4)) return 4;
    if (!check(TEST_MSRC_INCIDENT_FILE_TYPE2,"invalid-test-value",0)) return 5;
    if (!check("<UPLOADINFO","invalid-test-value",0)) return 6;
    puts("OK FreeRDP invitation samples (2, 4, 4 endpoints), wrong password and incomplete XML");
    return 0;
}
