#ifndef PROTOCOL_H
#define PROTOCOL_H

#include "payload_common.h"

#include <stdint.h>
#include <stddef.h>

typedef enum {
    CMD_UNKNOWN = 0,
    CMD_PING,
    CMD_STATUS,
    CMD_SEND,
    CMD_GET_RESULT_INFO,
    CMD_GET_RESULT,
    CMD_READY,
    CMD_RESULT_RX_OK,
    CMD_ENTER_UPDATE_MODE
} payload_cmd_type_t;

typedef struct {
    payload_cmd_type_t type;
    uint32_t frame_id;
    uint32_t size;
    uint32_t crc32;
} payload_command_t;

int protocol_configure_uart(int fd);
int protocol_write_all(int fd, const void *buf, size_t len);
int protocol_printf(int fd, const char *fmt, ...);
int protocol_read_line(int fd, char *line, size_t line_sz);
int protocol_read_line_timeout(int fd, char *line, size_t line_sz, int timeout_ms);
void protocol_strip_crlf(char *line);
payload_command_t protocol_parse_command(const char *line);

#endif /* PROTOCOL_H */
