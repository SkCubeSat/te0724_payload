#ifndef PAYLOAD_COMMON_H
#define PAYLOAD_COMMON_H

#include <stdint.h>
#include <stddef.h>

#define PAYLOAD_UART_DEV "/dev/ttyPS0"
#define PAYLOAD_LINE_BUF_SZ 512
#define PAYLOAD_IO_BUF_SZ 4096

#define PAYLOAD_DATA_DIR "/data"
#define PAYLOAD_INBOX_DIR "/data/inbox"
#define PAYLOAD_RESULTS_DIR "/data/results"
#define PAYLOAD_TMP_DIR "/data/tmp"
#define PAYLOAD_LOGS_DIR "/data/logs"

#define PAYLOAD_RESULT_WIDTH 64u
#define PAYLOAD_RESULT_HEIGHT 48u
#define PAYLOAD_RESULT_BPP 4u
#define PAYLOAD_RESULT_SIZE (PAYLOAD_RESULT_WIDTH * PAYLOAD_RESULT_HEIGHT * PAYLOAD_RESULT_BPP)

#define PAYLOAD_MAX_FRAME_SIZE (8u * 1024u * 1024u)

#define PAYLOAD_DEFAULT_RESULT_TIMEOUT_MS 10000

/*
 * State names are intentionally protocol-visible. STATUS returns these strings.
 */
typedef enum {
    STATE_BOOTING = 0,
    STATE_IDLE,
    STATE_RX_IMAGE,
    STATE_VERIFY_IMAGE,
    STATE_PROCESSING,
    STATE_RESULT_READY,
    STATE_SENDING_RESULT,
    STATE_ERROR
} payload_state_t;

typedef struct {
    uint32_t frame_id;
    uint32_t size;
    uint32_t crc32;
    char path[256];
} payload_frame_info_t;

typedef struct {
    uint32_t frame_id;
    uint32_t width;
    uint32_t height;
    uint32_t bytes_per_pixel;
    uint32_t size;
    uint32_t crc32;
    const char *format;
    const char *backend;
    uint8_t *data;
} payload_snn_output_t;

typedef struct {
    payload_state_t state;
    uint32_t current_frame_id;
    uint32_t last_result_frame_id;
} payload_context_t;

const char *payload_state_to_str(payload_state_t state);

#endif /* PAYLOAD_COMMON_H */
