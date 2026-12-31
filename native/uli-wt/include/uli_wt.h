#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* =========================================================================
 * Uli Engine WebTransport Client API (streams + datagrams + HMAC ticket)
 * Works on Linux x64, Windows x64, Android (arm64-v8a / armeabi-v7a)
 * ========================================================================= */

/* Event codes returned by uli_wt_poll() */
enum {
    ULI_WT_EVENT_NONE = 0,
    ULI_WT_EVENT_CONNECTED = 1,
    ULI_WT_EVENT_DISCONNECTED = 2,
    ULI_WT_EVENT_DATAGRAM = 3,
    ULI_WT_EVENT_STREAM_MSG = 4,
    ULI_WT_EVENT_TRANSFER_CHUNK = 5,
    ULI_WT_EVENT_ERROR = 6
};

/*
 * Connect to a WebTransport endpoint (e.g. "https://example.com:4433/wt").
 * - origin: optional HTTP origin header (may be NULL or empty)
 * - ticket: optional HMAC ticket string ("<b64>.<b64>") appended as ?ticket=...
 * - cert_sha256_hex: optional 64-char hex SHA-256 hash of server leaf cert (for 14-day pinned dev certs)
 * - skip_cert_verify: non-zero to accept self-signed certs (DEV/LAN only!)
 */
void* uli_wt_create(
    const char* url,
    const char* origin,
    const char* ticket,
    const char* cert_sha256_hex,
    int skip_cert_verify
);

/* Connection state: 0=connecting, 1=open, 2=closed, 3=error */
int uli_wt_state(void* handle);

/* Pop next queued event code (0 if queue empty). Use uli_wt_event_len()/uli_wt_event_read() for payload. */
int uli_wt_poll(void* handle);
int uli_wt_event_len(void* handle);
int uli_wt_event_read(void* handle, uint8_t* dst, int cap);

/* Unreliable UDP datagram (arrow hits, combos, live scores, voice frames). Returns 0 on queue success. */
int uli_wt_send_datagram(void* handle, const uint8_t* data, int len);

/* Reliable framed message on the room chat/control bidirectional stream (u32 LE length prefix). */
int uli_wt_send_stream_msg(void* handle, const uint8_t* data, int len);

/* Reliable mod-transfer chunk on a dedicated unidirectional stream. */
int uli_wt_send_transfer_chunk(void* handle, const uint8_t* data, int len);

/* Last error/disconnect code and UTF-8 message. */
int uli_wt_code(void* handle);
const char* uli_wt_message(void* handle);

/* Graceful close and full destruction. */
void uli_wt_close(void* handle, int code, const char* reason);
void uli_wt_destroy(void* handle);

/* =========================================================================
 * Drop-in Colyseus H3 Native C ABI (matches colyseus-haxe origin/h3)
 * ========================================================================= */
void* colyseus_h3_create(
    const char* url,
    const char* origin,
    int skip_certificate_validation,
    const char* ca_cert_file,
    const char* pinned_certificate_file
);
int colyseus_h3_poll(void* handle);
int colyseus_h3_available(void* handle);
int colyseus_h3_read(void* handle, uint8_t* dest, int capacity);
int colyseus_h3_write(void* handle, const uint8_t* data, int length);
int colyseus_h3_code(void* handle);
const char* colyseus_h3_message(void* handle);
void colyseus_h3_close(void* handle, int code, const char* reason);
void colyseus_h3_destroy(void* handle);

#ifdef __cplusplus
}
#endif
