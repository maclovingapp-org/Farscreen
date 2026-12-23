// The FreeRDP side of Farscreen's RDP sessions. One FRDPSession per connection; frdp_run blocks on its own
// thread. Input functions may be called from any thread and are serialised by a mutex.

#include "FreeRDPBridge.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include <freerdp/freerdp.h>
#include <freerdp/client.h>
#include <freerdp/client/cmdline.h>
#include <freerdp/client/channels.h>
#include <freerdp/client/cliprdr.h>
#include <freerdp/client/disp.h>
#include <freerdp/channels/disp.h>
#include <freerdp/channels/cliprdr.h>
#include <freerdp/constants.h>
#include <freerdp/error.h>
#include <freerdp/event.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/gdi/gfx.h>
#include <freerdp/graphics.h>
#include <freerdp/codec/color.h>
#include <freerdp/input.h>
#include <freerdp/settings.h>
#include <winpr/string.h>
#include <winpr/synch.h>
#include <winpr/wlog.h>

#define CF_UNICODETEXT_ID 13

struct FRDPSession {
    rdpContext *context;
    FRDPCallbacks cb;
    pthread_mutex_t lock;
    int connected;
    int aborted;
    int certificateRejected;
    CliprdrClientContext *cliprdr;
    DispClientContext *disp;
    int clipboardReady;
    char *localClipboard;
    int remoteHasText;
    int lastButtons;
};

typedef struct {
    rdpClientContext common;
    FRDPSession *session;
} FRDPContext;

typedef struct {
    rdpPointer pointer;
    BYTE *rgba;
} FRDPPointer;

static FRDPSession *session_of(rdpContext *context) {
    return context ? ((FRDPContext *)context)->session : NULL;
}

// MARK: Painting

static BOOL bridge_begin_paint(rdpContext *context) {
    rdpGdi *gdi = context->gdi;
    if (gdi && gdi->primary && gdi->primary->hdc && gdi->primary->hdc->hwnd) {
        gdi->primary->hdc->hwnd->invalid->null = TRUE;
        gdi->primary->hdc->hwnd->ninvalid = 0;
    }
    return TRUE;
}

static BOOL bridge_end_paint(rdpContext *context) {
    FRDPSession *s = session_of(context);
    rdpGdi *gdi = context->gdi;
    if (!s || !gdi || !gdi->primary || !gdi->primary->hdc || !gdi->primary->hdc->hwnd) return TRUE;
    HGDI_WND hwnd = gdi->primary->hdc->hwnd;
    if (hwnd->invalid->null || hwnd->ninvalid <= 0) return TRUE;
    int32_t count = hwnd->ninvalid;
    int32_t *rects = malloc(sizeof(int32_t) * 4 * (size_t)count);
    if (!rects) return TRUE;
    for (int32_t i = 0; i < count; i++) {
        rects[i * 4 + 0] = hwnd->cinvalid[i].x;
        rects[i * 4 + 1] = hwnd->cinvalid[i].y;
        rects[i * 4 + 2] = hwnd->cinvalid[i].w;
        rects[i * 4 + 3] = hwnd->cinvalid[i].h;
    }
    if (s->cb.on_frame)
        s->cb.on_frame(s->cb.owner, gdi->primary_buffer, gdi->stride, gdi->width, gdi->height, rects, (uint32_t)count);
    free(rects);
    return TRUE;
}

static BOOL bridge_desktop_resize(rdpContext *context) {
    FRDPSession *s = session_of(context);
    rdpSettings *settings = context->settings;
    UINT32 w = freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth);
    UINT32 h = freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight);
    if (!gdi_resize(context->gdi, w, h)) return FALSE;
    if (s && s->cb.on_resize) s->cb.on_resize(s->cb.owner, w, h);
    return TRUE;
}

static BOOL bridge_set_indicators(rdpContext *context, UINT16 flags) {
    (void)context;
    (void)flags;
    return TRUE;
}

static BOOL bridge_set_ime(rdpContext *context, UINT16 id, UINT32 state, UINT32 mode) {
    (void)context;
    (void)id;
    (void)state;
    (void)mode;
    return TRUE;
}

static BOOL bridge_play_sound(rdpContext *context, const PLAY_SOUND_UPDATE *sound) {
    (void)context;
    (void)sound;
    return TRUE;
}

// MARK: Pointer

static BOOL pointer_new(rdpContext *context, rdpPointer *pointer) {
    FRDPPointer *p = (FRDPPointer *)pointer;
    size_t size = (size_t)pointer->width * pointer->height * 4;
    if (size == 0) return TRUE;
    p->rgba = calloc(1, size);
    if (!p->rgba) return FALSE;
    if (!freerdp_image_copy_from_pointer_data(p->rgba, PIXEL_FORMAT_RGBA32, pointer->width * 4, 0, 0, pointer->width,
                                              pointer->height, pointer->xorMaskData, pointer->lengthXorMask,
                                              pointer->andMaskData, pointer->lengthAndMask, pointer->xorBpp,
                                              &context->gdi->palette)) {
        free(p->rgba);
        p->rgba = NULL;
        return FALSE;
    }
    return TRUE;
}

static void pointer_free(rdpContext *context, rdpPointer *pointer) {
    (void)context;
    FRDPPointer *p = (FRDPPointer *)pointer;
    free(p->rgba);
    p->rgba = NULL;
}

static BOOL pointer_set(rdpContext *context, rdpPointer *pointer) {
    FRDPSession *s = session_of(context);
    FRDPPointer *p = (FRDPPointer *)pointer;
    if (s && s->cb.on_pointer && p->rgba)
        s->cb.on_pointer(s->cb.owner, p->rgba, pointer->width, pointer->height, pointer->xPos, pointer->yPos);
    return TRUE;
}

static BOOL pointer_set_null(rdpContext *context) {
    FRDPSession *s = session_of(context);
    if (s && s->cb.on_pointer) s->cb.on_pointer(s->cb.owner, NULL, 1, 0, 0, 0);
    return TRUE;
}

static BOOL pointer_set_default(rdpContext *context) {
    FRDPSession *s = session_of(context);
    if (s && s->cb.on_pointer) s->cb.on_pointer(s->cb.owner, NULL, 0, 0, 0, 0);
    return TRUE;
}

static BOOL pointer_set_position(rdpContext *context, UINT32 x, UINT32 y) {
    (void)context;
    (void)x;
    (void)y;
    return TRUE;
}

// MARK: Clipboard

static UINT clip_send_format_list(FRDPSession *s) {
    CliprdrClientContext *clip = s->cliprdr;
    if (!clip || !s->clipboardReady) return CHANNEL_RC_OK;
    CLIPRDR_FORMAT format = { 0 };
    format.formatId = CF_UNICODETEXT_ID;
    format.formatName = NULL;
    CLIPRDR_FORMAT_LIST list = { 0 };
    list.common.msgType = CB_FORMAT_LIST;
    list.numFormats = s->localClipboard ? 1 : 0;
    list.formats = s->localClipboard ? &format : NULL;
    return clip->ClientFormatList(clip, &list);
}

static UINT clip_monitor_ready(CliprdrClientContext *clip, const CLIPRDR_MONITOR_READY *ready) {
    (void)ready;
    FRDPSession *s = (FRDPSession *)clip->custom;
    if (!s) return CHANNEL_RC_OK;
    CLIPRDR_GENERAL_CAPABILITY_SET general = { 0 };
    general.capabilitySetType = CB_CAPSTYPE_GENERAL;
    general.capabilitySetLength = CB_CAPSTYPE_GENERAL_LEN;
    general.version = CB_CAPS_VERSION_2;
    general.generalFlags = CB_USE_LONG_FORMAT_NAMES;
    CLIPRDR_CAPABILITIES caps = { 0 };
    caps.cCapabilitiesSets = 1;
    caps.capabilitySets = (CLIPRDR_CAPABILITY_SET *)&general;
    UINT rc = clip->ClientCapabilities(clip, &caps);
    if (rc != CHANNEL_RC_OK) return rc;
    pthread_mutex_lock(&s->lock);
    s->clipboardReady = 1;
    rc = clip_send_format_list(s);
    pthread_mutex_unlock(&s->lock);
    return rc;
}

static UINT clip_server_capabilities(CliprdrClientContext *clip, const CLIPRDR_CAPABILITIES *caps) {
    (void)clip;
    (void)caps;
    return CHANNEL_RC_OK;
}

static UINT clip_server_format_list(CliprdrClientContext *clip, const CLIPRDR_FORMAT_LIST *list) {
    FRDPSession *s = (FRDPSession *)clip->custom;
    CLIPRDR_FORMAT_LIST_RESPONSE response = { 0 };
    response.common.msgType = CB_FORMAT_LIST_RESPONSE;
    response.common.msgFlags = CB_RESPONSE_OK;
    UINT rc = clip->ClientFormatListResponse(clip, &response);
    if (rc != CHANNEL_RC_OK || !s) return rc;
    int hasText = 0;
    for (UINT32 i = 0; i < list->numFormats; i++)
        if (list->formats[i].formatId == CF_UNICODETEXT_ID) hasText = 1;
    s->remoteHasText = hasText;
    if (hasText) {
        CLIPRDR_FORMAT_DATA_REQUEST request = { 0 };
        request.common.msgType = CB_FORMAT_DATA_REQUEST;
        request.requestedFormatId = CF_UNICODETEXT_ID;
        clip->lastRequestedFormatId = CF_UNICODETEXT_ID;
        rc = clip->ClientFormatDataRequest(clip, &request);
    }
    return rc;
}

static UINT clip_server_format_list_response(CliprdrClientContext *clip, const CLIPRDR_FORMAT_LIST_RESPONSE *r) {
    (void)clip;
    (void)r;
    return CHANNEL_RC_OK;
}

static UINT clip_server_format_data_request(CliprdrClientContext *clip, const CLIPRDR_FORMAT_DATA_REQUEST *request) {
    FRDPSession *s = (FRDPSession *)clip->custom;
    CLIPRDR_FORMAT_DATA_RESPONSE response = { 0 };
    response.common.msgType = CB_FORMAT_DATA_RESPONSE;
    WCHAR *wide = NULL;
    size_t wideLen = 0;
    if (s) {
        pthread_mutex_lock(&s->lock);
        if (request->requestedFormatId == CF_UNICODETEXT_ID && s->localClipboard)
            wide = ConvertUtf8ToWCharAlloc(s->localClipboard, &wideLen);
        pthread_mutex_unlock(&s->lock);
    }
    if (wide) {
        response.common.msgFlags = CB_RESPONSE_OK;
        response.common.dataLen = (UINT32)((wideLen + 1) * sizeof(WCHAR));
        response.requestedFormatData = (const BYTE *)wide;
    } else {
        response.common.msgFlags = CB_RESPONSE_FAIL;
    }
    UINT rc = clip->ClientFormatDataResponse(clip, &response);
    free(wide);
    return rc;
}

static UINT clip_server_format_data_response(CliprdrClientContext *clip, const CLIPRDR_FORMAT_DATA_RESPONSE *response) {
    FRDPSession *s = (FRDPSession *)clip->custom;
    if (!s || response->common.msgFlags != CB_RESPONSE_OK || !response->requestedFormatData) return CHANNEL_RC_OK;
    size_t units = response->common.dataLen / sizeof(WCHAR);
    const WCHAR *wide = (const WCHAR *)response->requestedFormatData;
    while (units > 0 && wide[units - 1] == 0) units--;
    size_t utf8Len = 0;
    char *utf8 = ConvertWCharNToUtf8Alloc(wide, units, &utf8Len);
    if (utf8) {
        if (s->cb.on_clipboard) s->cb.on_clipboard(s->cb.owner, utf8);
        free(utf8);
    }
    return CHANNEL_RC_OK;
}

static void clip_attach(FRDPSession *s, CliprdrClientContext *clip) {
    pthread_mutex_lock(&s->lock);
    s->cliprdr = clip;
    s->clipboardReady = 0;
    pthread_mutex_unlock(&s->lock);
    clip->custom = s;
    clip->MonitorReady = clip_monitor_ready;
    clip->ServerCapabilities = clip_server_capabilities;
    clip->ServerFormatList = clip_server_format_list;
    clip->ServerFormatListResponse = clip_server_format_list_response;
    clip->ServerFormatDataRequest = clip_server_format_data_request;
    clip->ServerFormatDataResponse = clip_server_format_data_response;
}

// MARK: Display control

static UINT disp_caps(DispClientContext *disp, UINT32 maxMonitors, UINT32 factorA, UINT32 factorB) {
    (void)maxMonitors;
    (void)factorA;
    (void)factorB;
    FRDPSession *s = (FRDPSession *)disp->custom;
    if (s && s->cb.on_capabilities) {
        rdpSettings *settings = s->context->settings;
        s->cb.on_capabilities(s->cb.owner, 1, freerdp_settings_get_bool(settings, FreeRDP_AudioPlayback),
                              freerdp_settings_get_bool(settings, FreeRDP_RedirectClipboard));
    }
    return CHANNEL_RC_OK;
}

// MARK: Channels

static void on_channel_connected(void *ctx, const ChannelConnectedEventArgs *e) {
    rdpContext *context = (rdpContext *)ctx;
    FRDPSession *s = session_of(context);
    if (!s) return;
    if (strcmp(e->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        clip_attach(s, (CliprdrClientContext *)e->pInterface);
    } else if (strcmp(e->name, DISP_DVC_CHANNEL_NAME) == 0) {
        DispClientContext *disp = (DispClientContext *)e->pInterface;
        disp->custom = s;
        disp->DisplayControlCaps = disp_caps;
        pthread_mutex_lock(&s->lock);
        s->disp = disp;
        pthread_mutex_unlock(&s->lock);
    } else {
        freerdp_client_OnChannelConnectedEventHandler(ctx, e);
    }
}

static void on_channel_disconnected(void *ctx, const ChannelDisconnectedEventArgs *e) {
    rdpContext *context = (rdpContext *)ctx;
    FRDPSession *s = session_of(context);
    if (!s) return;
    if (strcmp(e->name, CLIPRDR_SVC_CHANNEL_NAME) == 0) {
        pthread_mutex_lock(&s->lock);
        s->cliprdr = NULL;
        s->clipboardReady = 0;
        pthread_mutex_unlock(&s->lock);
    } else if (strcmp(e->name, DISP_DVC_CHANNEL_NAME) == 0) {
        pthread_mutex_lock(&s->lock);
        s->disp = NULL;
        pthread_mutex_unlock(&s->lock);
    } else {
        freerdp_client_OnChannelDisconnectedEventHandler(ctx, e);
    }
}

// MARK: Connection callbacks

static BOOL bridge_pre_connect(freerdp *instance) {
    rdpSettings *settings = instance->context->settings;
    if (!freerdp_settings_set_bool(settings, FreeRDP_CertificateCallbackPreferPEM, TRUE)) return FALSE;
    if (!freerdp_settings_set_uint32(settings, FreeRDP_OsMajorType, OSMAJORTYPE_MACINTOSH)) return FALSE;
    if (!freerdp_settings_set_uint32(settings, FreeRDP_OsMinorType, OSMINORTYPE_UNSPECIFIED)) return FALSE;
    PubSub_SubscribeChannelConnected(instance->context->pubSub, on_channel_connected);
    PubSub_SubscribeChannelDisconnected(instance->context->pubSub, on_channel_disconnected);
    return TRUE;
}

static BOOL bridge_post_connect(freerdp *instance) {
    rdpContext *context = instance->context;
    if (!gdi_init(instance, PIXEL_FORMAT_BGRA32)) return FALSE;
    context->update->BeginPaint = bridge_begin_paint;
    context->update->EndPaint = bridge_end_paint;
    context->update->DesktopResize = bridge_desktop_resize;
    context->update->SetKeyboardIndicators = bridge_set_indicators;
    context->update->SetKeyboardImeStatus = bridge_set_ime;
    context->update->PlaySound = bridge_play_sound;

    rdpPointer pointer = { 0 };
    pointer.size = sizeof(FRDPPointer);
    pointer.New = pointer_new;
    pointer.Free = pointer_free;
    pointer.Set = pointer_set;
    pointer.SetNull = pointer_set_null;
    pointer.SetDefault = pointer_set_default;
    pointer.SetPosition = pointer_set_position;
    graphics_register_pointer(context->graphics, &pointer);

    FRDPSession *s = session_of(context);
    if (s) {
        if (s->cb.on_resize) s->cb.on_resize(s->cb.owner, context->gdi->width, context->gdi->height);
        pthread_mutex_lock(&s->lock);
        s->connected = 1;
        pthread_mutex_unlock(&s->lock);
        if (s->cb.on_capabilities)
            s->cb.on_capabilities(s->cb.owner, 0, freerdp_settings_get_bool(context->settings, FreeRDP_AudioPlayback),
                                  freerdp_settings_get_bool(context->settings, FreeRDP_RedirectClipboard));
        if (s->cb.on_state) s->cb.on_state(s->cb.owner, FRDP_STATE_CONNECTED);
    }
    return TRUE;
}

static void bridge_post_disconnect(freerdp *instance) {
    if (!instance || !instance->context) return;
    FRDPSession *s = session_of(instance->context);
    if (s) {
        pthread_mutex_lock(&s->lock);
        s->connected = 0;
        s->cliprdr = NULL;
        s->disp = NULL;
        pthread_mutex_unlock(&s->lock);
    }
    PubSub_UnsubscribeChannelConnected(instance->context->pubSub, on_channel_connected);
    PubSub_UnsubscribeChannelDisconnected(instance->context->pubSub, on_channel_disconnected);
    gdi_free(instance);
}

static DWORD bridge_verify_certificate(freerdp *instance, const char *host, UINT16 port, const char *common_name,
                                       const char *subject, const char *issuer, const char *fingerprint, DWORD flags) {
    (void)common_name;
    FRDPSession *s = session_of(instance->context);
    if (!s || !s->cb.on_verify_certificate) return 0;
    int accepted = s->cb.on_verify_certificate(s->cb.owner, host, port, fingerprint, subject, issuer, flags);
    if (!accepted) s->certificateRejected = 1;
    // 2 = accept for this connection only: Farscreen keeps its own list of accepted identities, so FreeRDP's
    // own store never decides on its own.
    return accepted ? 2 : 0;
}

static DWORD bridge_verify_changed_certificate(freerdp *instance, const char *host, UINT16 port,
                                               const char *common_name, const char *subject, const char *issuer,
                                               const char *new_fingerprint, const char *old_subject,
                                               const char *old_issuer, const char *old_fingerprint, DWORD flags) {
    (void)old_subject;
    (void)old_issuer;
    (void)old_fingerprint;
    return bridge_verify_certificate(instance, host, port, common_name, subject, issuer, new_fingerprint, flags);
}

static void replace_string(char **target, const char *value) {
    free(*target);
    *target = value ? strdup(value) : NULL;
}

static BOOL bridge_authenticate(freerdp *instance, char **username, char **password, char **domain,
                                rdp_auth_reason reason) {
    (void)reason;
    FRDPSession *s = session_of(instance->context);
    if (!s || !s->cb.on_authenticate) return FALSE;
    if (*username && **username && *password && **password) return TRUE;
    char user[256] = { 0 }, pass[512] = { 0 }, dom[256] = { 0 };
    if (*username) strlcpy(user, *username, sizeof(user));
    if (*domain) strlcpy(dom, *domain, sizeof(dom));
    if (s->cb.on_state) s->cb.on_state(s->cb.owner, FRDP_STATE_AUTHENTICATING);
    if (!s->cb.on_authenticate(s->cb.owner, user, sizeof(user), pass, sizeof(pass), dom, sizeof(dom))) {
        memset(pass, 0, sizeof(pass));
        return FALSE;
    }
    replace_string(username, user);
    replace_string(password, pass);
    replace_string(domain, dom[0] ? dom : NULL);
    memset(pass, 0, sizeof(pass));
    return TRUE;
}

static int bridge_logon_error(freerdp *instance, UINT32 data, UINT32 type) {
    (void)instance;
    (void)data;
    (void)type;
    return 1;
}

static BOOL bridge_client_new(freerdp *instance, rdpContext *context) {
    (void)context;
    instance->PreConnect = bridge_pre_connect;
    instance->PostConnect = bridge_post_connect;
    instance->PostDisconnect = bridge_post_disconnect;
    instance->VerifyCertificateEx = bridge_verify_certificate;
    instance->VerifyChangedCertificateEx = bridge_verify_changed_certificate;
    instance->AuthenticateEx = bridge_authenticate;
    instance->LogonErrorInfo = bridge_logon_error;
    return TRUE;
}

static void bridge_client_free(freerdp *instance, rdpContext *context) {
    (void)instance;
    (void)context;
}

// MARK: Public interface

static pthread_once_t global_once = PTHREAD_ONCE_INIT;

static void global_init(void) {
    // No connection details in logs: FreeRDP logs host names and user names at its default levels.
    wLog *root = WLog_GetRoot();
    if (root) WLog_SetLogLevel(root, getenv("FARSCREEN_RDP_LOG") ? WLOG_DEBUG : WLOG_OFF);
}

FRDPSession *frdp_new(const FRDPConfig *config, FRDPCallbacks callbacks) {
    pthread_once(&global_once, global_init);
    FRDPSession *s = calloc(1, sizeof(FRDPSession));
    if (!s) return NULL;
    s->cb = callbacks;
    pthread_mutex_init(&s->lock, NULL);

    RDP_CLIENT_ENTRY_POINTS entry = { 0 };
    entry.Version = 1;
    entry.Size = sizeof(RDP_CLIENT_ENTRY_POINTS_V1);
    entry.ContextSize = sizeof(FRDPContext);
    entry.ClientNew = bridge_client_new;
    entry.ClientFree = bridge_client_free;
    rdpContext *context = freerdp_client_context_new(&entry);
    if (!context) {
        free(s);
        return NULL;
    }
    ((FRDPContext *)context)->session = s;
    s->context = context;

    rdpSettings *settings = context->settings;
    BOOL ok = TRUE;
    ok &= freerdp_settings_set_string(settings, FreeRDP_ServerHostname, config->host);
    ok &= freerdp_settings_set_uint32(settings, FreeRDP_ServerPort, config->port);
    if (config->configPath && *config->configPath)
        ok &= freerdp_settings_set_string(settings, FreeRDP_ConfigPath, config->configPath);
    if (config->username && *config->username) ok &= freerdp_settings_set_string(settings, FreeRDP_Username, config->username);
    if (config->password && *config->password) ok &= freerdp_settings_set_string(settings, FreeRDP_Password, config->password);
    if (config->domain && *config->domain) ok &= freerdp_settings_set_string(settings, FreeRDP_Domain, config->domain);
    UINT32 width = config->width & ~1u, height = config->height;
    if (width < 640) width = 640;
    if (height < 480) height = 480;
    ok &= freerdp_settings_set_uint32(settings, FreeRDP_DesktopWidth, width);
    ok &= freerdp_settings_set_uint32(settings, FreeRDP_DesktopHeight, height);
    if (config->scalePercent > 100) {
        ok &= freerdp_settings_set_uint32(settings, FreeRDP_DesktopScaleFactor, config->scalePercent);
        ok &= freerdp_settings_set_uint32(settings, FreeRDP_DeviceScaleFactor, 100);
    }
    ok &= freerdp_settings_set_uint32(settings, FreeRDP_KeyboardLayout, config->keyboardLayout);
    ok &= freerdp_settings_set_uint32(settings, FreeRDP_ColorDepth, 32);
    // Security: TLS and Network Level Authentication only; never the old RDP security without a certificate.
    ok &= freerdp_settings_set_bool(settings, FreeRDP_NlaSecurity, TRUE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_TlsSecurity, TRUE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_RdpSecurity, FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_ExtSecurity, FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_IgnoreCertificate, FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_AutoAcceptCertificate, FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_AutoReconnectionEnabled, FALSE);
    // Graphics
    ok &= freerdp_settings_set_bool(settings, FreeRDP_SoftwareGdi, TRUE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_SupportGraphicsPipeline, TRUE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_GfxH264, FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_GfxAVC444, FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_GfxAVC444v2, FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_RemoteFxCodec, TRUE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_GfxProgressive, config->quality != 0);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_NetworkAutoDetect, TRUE);
    ok &= freerdp_settings_set_uint32(settings, FreeRDP_ConnectionType, config->quality == 2 ? CONNECTION_TYPE_BROADBAND_LOW : CONNECTION_TYPE_LAN);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_AllowFontSmoothing, TRUE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_AllowDesktopComposition, config->quality != 2);
    // Channels
    ok &= freerdp_settings_set_bool(settings, FreeRDP_SupportDisplayControl, TRUE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_DynamicResolutionUpdate, TRUE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_RedirectClipboard, config->clipboard ? TRUE : FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_AudioPlayback, config->audio ? TRUE : FALSE);
    ok &= freerdp_settings_set_bool(settings, FreeRDP_RemoteConsoleAudio, FALSE);
    if (config->audio) {
        const char *args[] = { "rdpsnd", "sys:mac" };
        ok &= freerdp_client_add_static_channel(settings, 2, args);
    }
    if (!ok) {
        frdp_free(s);
        return NULL;
    }
    return s;
}

static int classify_error(FRDPSession *s, UINT32 code) {
    if (s->certificateRejected) return FRDP_ERROR_CERTIFICATE_REJECTED;
    if (s->aborted) return FRDP_ERROR_CANCELLED;
    switch (code) {
    case FREERDP_ERROR_SUCCESS: return FRDP_ERROR_NONE;
    case FREERDP_ERROR_AUTHENTICATION_FAILED:
    case FREERDP_ERROR_CONNECT_LOGON_FAILURE:
    case FREERDP_ERROR_CONNECT_WRONG_PASSWORD:
    case FREERDP_ERROR_CONNECT_NO_OR_MISSING_CREDENTIALS:
        return FRDP_ERROR_AUTHENTICATION;
    case FREERDP_ERROR_CONNECT_ACCESS_DENIED:
    case FREERDP_ERROR_CONNECT_ACCOUNT_DISABLED:
    case FREERDP_ERROR_CONNECT_ACCOUNT_RESTRICTION:
    case FREERDP_ERROR_CONNECT_ACCOUNT_LOCKED_OUT:
    case FREERDP_ERROR_CONNECT_ACCOUNT_EXPIRED:
    case FREERDP_ERROR_CONNECT_PASSWORD_EXPIRED:
    case FREERDP_ERROR_CONNECT_PASSWORD_MUST_CHANGE:
    case FREERDP_ERROR_CONNECT_PASSWORD_CERTAINLY_EXPIRED:
        return FRDP_ERROR_ACCOUNT;
    case FREERDP_ERROR_DNS_NAME_NOT_FOUND:
        return FRDP_ERROR_HOST_NOT_FOUND;
    case FREERDP_ERROR_CONNECT_CANCELLED:
        return FRDP_ERROR_CANCELLED;
    case FREERDP_ERROR_TLS_CONNECT_FAILED:
    case FREERDP_ERROR_SECURITY_NEGO_CONNECT_FAILED:
        return FRDP_ERROR_SECURITY;
    case FREERDP_ERROR_CONNECT_FAILED:
    case FREERDP_ERROR_CONNECT_TRANSPORT_FAILED:
        return s->connected ? FRDP_ERROR_NETWORK : FRDP_ERROR_REFUSED;
    default:
        break;
    }
    if (((code >> 16) & 0xFFFF) == FREERDP_ERROR_ERRINFO_CLASS) return FRDP_ERROR_SERVER_ENDED;
    return s->connected ? FRDP_ERROR_NETWORK : FRDP_ERROR_OTHER;
}

int frdp_run(FRDPSession *s) {
    if (!s) return FRDP_ERROR_OTHER;
    freerdp *instance = s->context->instance;
    if (s->cb.on_state) s->cb.on_state(s->cb.owner, FRDP_STATE_CONNECTING);
    BOOL connected = freerdp_connect(instance);
    UINT32 code = freerdp_get_last_error(s->context);
    if (connected) {
        HANDLE handles[MAXIMUM_WAIT_OBJECTS] = { 0 };
        while (!freerdp_shall_disconnect_context(s->context)) {
            DWORD count = freerdp_get_event_handles(s->context, handles, ARRAYSIZE(handles));
            if (count == 0) break;
            DWORD status = WaitForMultipleObjects(count, handles, FALSE, INFINITE);
            if (status == WAIT_FAILED) break;
            if (!freerdp_check_event_handles(s->context)) break;
        }
        code = freerdp_get_last_error(s->context);
        int wasConnected = s->connected;
        freerdp_disconnect(instance);
        s->connected = wasConnected;
    }
    int kind = classify_error(s, code);
    s->connected = 0;
    if (kind == FRDP_ERROR_NONE && connected && !s->aborted) kind = FRDP_ERROR_SERVER_ENDED;
    return kind;
}

const char *frdp_last_error_text(FRDPSession *s) {
    if (!s) return "";
    return freerdp_get_last_error_string(freerdp_get_last_error(s->context));
}

void frdp_abort(FRDPSession *s) {
    if (!s) return;
    pthread_mutex_lock(&s->lock);
    s->aborted = 1;
    pthread_mutex_unlock(&s->lock);
    freerdp_abort_connect_context(s->context);
}

void frdp_free(FRDPSession *s) {
    if (!s) return;
    if (s->context) freerdp_client_context_free(s->context);
    free(s->localClipboard);
    pthread_mutex_destroy(&s->lock);
    free(s);
}

static int ready_for_input(FRDPSession *s) {
    return s && s->connected && !s->aborted && s->context && s->context->input;
}

void frdp_send_scancode(FRDPSession *s, uint16_t scancode, int extended, int down) {
    pthread_mutex_lock(&s->lock);
    if (ready_for_input(s)) {
        UINT32 code = MAKE_RDP_SCANCODE(scancode, extended ? TRUE : FALSE);
        (void)freerdp_input_send_keyboard_event_ex(s->context->input, down ? TRUE : FALSE, FALSE, code);
    }
    pthread_mutex_unlock(&s->lock);
}

void frdp_send_unicode(FRDPSession *s, uint16_t code, int down) {
    pthread_mutex_lock(&s->lock);
    if (ready_for_input(s))
        (void)freerdp_input_send_unicode_keyboard_event(s->context->input, down ? 0 : KBD_FLAGS_RELEASE, code);
    pthread_mutex_unlock(&s->lock);
}

void frdp_send_pointer(FRDPSession *s, int32_t x, int32_t y, uint8_t buttons) {
    pthread_mutex_lock(&s->lock);
    if (ready_for_input(s)) {
        UINT16 px = (UINT16)(x < 0 ? 0 : x), py = (UINT16)(y < 0 ? 0 : y);
        int changed = buttons ^ s->lastButtons;
        if (!changed) {
            (void)freerdp_input_send_mouse_event(s->context->input, PTR_FLAGS_MOVE, px, py);
        } else {
            static const struct { int bit; UINT16 flag; } map[] = { { 1, PTR_FLAGS_BUTTON1 }, { 2, PTR_FLAGS_BUTTON3 }, { 4, PTR_FLAGS_BUTTON2 } };
            for (size_t i = 0; i < 3; i++) {
                if (!(changed & map[i].bit)) continue;
                UINT16 flags = map[i].flag | ((buttons & map[i].bit) ? PTR_FLAGS_DOWN : 0);
                (void)freerdp_input_send_mouse_event(s->context->input, flags, px, py);
            }
        }
        s->lastButtons = buttons;
    }
    pthread_mutex_unlock(&s->lock);
}

static void send_wheel_part(FRDPSession *s, UINT16 baseFlag, int32_t amount, UINT16 x, UINT16 y) {
    // Positive values scroll up (or right for horizontal); each event carries up to 255 units.
    while (amount != 0) {
        int32_t step = amount > 255 ? 255 : (amount < -255 ? -255 : amount);
        UINT16 flags = baseFlag;
        if (step < 0) flags |= PTR_FLAGS_WHEEL_NEGATIVE | (UINT16)((0x100 + step) & 0xFF);
        else flags |= (UINT16)(step & 0xFF);
        (void)freerdp_input_send_mouse_event(s->context->input, flags, x, y);
        amount -= step;
    }
}

void frdp_send_wheel(FRDPSession *s, int32_t x, int32_t y, int32_t vertical, int32_t horizontal) {
    pthread_mutex_lock(&s->lock);
    if (ready_for_input(s)) {
        UINT16 px = (UINT16)(x < 0 ? 0 : x), py = (UINT16)(y < 0 ? 0 : y);
        if (vertical) send_wheel_part(s, PTR_FLAGS_WHEEL, -vertical, px, py);
        if (horizontal) send_wheel_part(s, PTR_FLAGS_HWHEEL, horizontal, px, py);
    }
    pthread_mutex_unlock(&s->lock);
}

void frdp_send_synchronize(FRDPSession *s, int capsLock) {
    pthread_mutex_lock(&s->lock);
    if (ready_for_input(s)) (void)freerdp_input_send_synchronize_event(s->context->input, capsLock ? KBD_SYNC_CAPS_LOCK : 0);
    pthread_mutex_unlock(&s->lock);
}

void frdp_set_clipboard_text(FRDPSession *s, const char *utf8) {
    if (!s) return;
    pthread_mutex_lock(&s->lock);
    free(s->localClipboard);
    s->localClipboard = utf8 ? strdup(utf8) : NULL;
    if (s->connected) (void)clip_send_format_list(s);
    pthread_mutex_unlock(&s->lock);
}

void frdp_resize(FRDPSession *s, uint32_t width, uint32_t height, uint32_t scalePercent) {
    if (!s) return;
    pthread_mutex_lock(&s->lock);
    DispClientContext *disp = s->connected ? s->disp : NULL;
    if (disp && disp->SendMonitorLayout) {
        DISPLAY_CONTROL_MONITOR_LAYOUT layout = { 0 };
        layout.Flags = DISPLAY_CONTROL_MONITOR_PRIMARY;
        layout.Width = width & ~1u;
        layout.Height = height;
        if (layout.Width < 200) layout.Width = 200;
        if (layout.Height < 200) layout.Height = 200;
        if (layout.Width > 8192) layout.Width = 8192;
        if (layout.Height > 8192) layout.Height = 8192;
        layout.Orientation = ORIENTATION_LANDSCAPE;
        layout.DesktopScaleFactor = scalePercent >= 100 && scalePercent <= 500 ? scalePercent : 100;
        layout.DeviceScaleFactor = 100;
        (void)disp->SendMonitorLayout(disp, 1, &layout);
    }
    pthread_mutex_unlock(&s->lock);
}

void frdp_refresh(FRDPSession *s) {
    if (!s) return;
    pthread_mutex_lock(&s->lock);
    if (ready_for_input(s) && s->context->update) {
        RECTANGLE_16 area = { 0, 0, (UINT16)s->context->gdi->width, (UINT16)s->context->gdi->height };
        (void)s->context->update->RefreshRect(s->context, 1, &area);
    }
    pthread_mutex_unlock(&s->lock);
}
