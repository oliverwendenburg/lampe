/*
 * mod_lampe_compat – nimmt Hoster-spezifische .htaccess-Befehle an, die lokal keine Bedeutung haben
 * (z. B. „FcgidWrapper …php82-fcgi-starter.fcgi .php“ bei Hetzner), und ignoriert sie.
 * Ohne dieses Modul bricht Apache solche Anfragen mit „Invalid command“ (Fehler 500) ab.
 */
#include "httpd.h"
#include "http_config.h"

static const char *ignore(cmd_parms *cmd, void *cfg, const char *args) { return NULL; }

#define IGNORE(name) AP_INIT_RAW_ARGS(name, ignore, NULL, RSRC_CONF | ACCESS_CONF | OR_ALL, "von Lampe ignoriert")

static const command_rec cmds[] = {
    IGNORE("FcgidWrapper"),
    IGNORE("FcgidMaxRequestLen"),
    IGNORE("FcgidIOTimeout"),
    IGNORE("FcgidBusyTimeout"),
    IGNORE("FcgidIdleTimeout"),
    IGNORE("FcgidConnectTimeout"),
    { NULL }
};

module AP_MODULE_DECLARE_DATA lampe_compat_module = {
    STANDARD20_MODULE_STUFF, NULL, NULL, NULL, NULL, cmds, NULL
};
