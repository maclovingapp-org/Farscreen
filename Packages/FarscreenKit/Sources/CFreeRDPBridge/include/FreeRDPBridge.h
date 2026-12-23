// Farscreen's small C interface to FreeRDP. Swift sees only these plain types; everything FreeRDP-specific
// stays in FreeRDPBridge.c.
#ifndef FARSCREEN_FREERDP_BRIDGE_H
#define FARSCREEN_FREERDP_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

typedef struct FRDPSession FRDPSession;

enum {
    FRDP_STATE_CONNECTING = 1,
    FRDP_STATE_AUTHENTICATING = 2,
    FRDP_STATE_CONNECTED = 3,
};

enum {
    FRDP_ERROR_NONE = 0,
    FRDP_ERROR_AUTHENTICATION = 1,
    FRDP_ERROR_HOST_NOT_FOUND = 2,
    FRDP_ERROR_REFUSED = 3,
    FRDP_ERROR_CANCELLED = 4,
    FRDP_ERROR_SECURITY = 5,
    FRDP_ERROR_NETWORK = 6,
    FRDP_ERROR_SERVER_ENDED = 7,
    FRDP_ERROR_CERTIFICATE_REJECTED = 8,
    FRDP_ERROR_OTHER = 9,
    FRDP_ERROR_ACCOUNT = 10,
};

typedef struct {
    void *owner;
    void (*on_state)(void *owner, int state);
    void (*on_resize)(void *owner, uint32_t width, uint32_t height);
    /// BGRA pixels of the whole desktop and the changed rectangles (x, y, w, h quadruples).
    void (*on_frame)(void *owner, const uint8_t *pixels, uint32_t stride, uint32_t width, uint32_t height,
                     const int32_t *rects, uint32_t rectCount);
    /// rgba == NULL and width == 0: the default pointer; rgba == NULL and width == 1: hidden.
    void (*on_pointer)(void *owner, const uint8_t *rgba, uint32_t width, uint32_t height, uint32_t hotX, uint32_t hotY);
    void (*on_clipboard)(void *owner, const char *utf8);
    /// Returns 0 to reject, 1 to accept.
    int (*on_verify_certificate)(void *owner, const char *host, uint16_t port, const char *pem,
                                 const char *subject, const char *issuer, uint32_t flags);
    /// Fills user, password and domain (NUL-terminated, within the given sizes). Returns 1 to continue, 0 to cancel.
    int (*on_authenticate)(void *owner, char *user, size_t userSize, char *password, size_t passwordSize,
                           char *domain, size_t domainSize);
    void (*on_capabilities)(void *owner, int canResize, int audio, int clipboard);
} FRDPCallbacks;

typedef struct {
    const char *host;
    uint16_t port;
    const char *username;
    const char *password;
    const char *domain;
    uint32_t width;
    uint32_t height;
    /// 100 or 200 (Retina).
    uint32_t scalePercent;
    uint32_t keyboardLayout;
    int audio;
    int clipboard;
    /// 0: best, 1: balanced, 2: fast.
    int quality;
    /// An empty folder for FreeRDP's own files, so its certificate store never decides on its own.
    const char *configPath;
} FRDPConfig;

FRDPSession *frdp_new(const FRDPConfig *config, FRDPCallbacks callbacks);
/// Connects and runs the session on the calling thread until it ends. Returns an FRDP_ERROR_ value.
int frdp_run(FRDPSession *session);
/// A readable description of the last FreeRDP error (static string).
const char *frdp_last_error_text(FRDPSession *session);
/// Ends the session from any thread.
void frdp_abort(FRDPSession *session);
void frdp_free(FRDPSession *session);

void frdp_send_scancode(FRDPSession *session, uint16_t scancode, int extended, int down);
void frdp_send_unicode(FRDPSession *session, uint16_t code, int down);
/// buttons: bit 0 left, bit 1 middle, bit 2 right.
void frdp_send_pointer(FRDPSession *session, int32_t x, int32_t y, uint8_t buttons);
/// Positive vertical scrolls down, positive horizontal scrolls right; in wheel units (120 per notch).
void frdp_send_wheel(FRDPSession *session, int32_t x, int32_t y, int32_t vertical, int32_t horizontal);
void frdp_send_synchronize(FRDPSession *session, int capsLock);
void frdp_set_clipboard_text(FRDPSession *session, const char *utf8);
void frdp_resize(FRDPSession *session, uint32_t width, uint32_t height, uint32_t scalePercent);
void frdp_refresh(FRDPSession *session);

#endif
