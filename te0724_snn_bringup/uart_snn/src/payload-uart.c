#include "frame_store.h"
#include "payload_common.h"
#include "process_frame.h"
#include "protocol.h"
#include "result_store.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/reboot.h>
#include <unistd.h>

static payload_context_t g_ctx = {
    .state = STATE_BOOTING,
    .current_frame_id = 0,
    .last_result_frame_id = 0,
};

static void set_state(payload_state_t state, uint32_t frame_id)
{
    g_ctx.state = state;
    g_ctx.current_frame_id = frame_id;
}

static int send_status(int uart_fd)
{
    if (g_ctx.state == STATE_IDLE || g_ctx.current_frame_id == 0) {
        return protocol_printf(uart_fd, "%s\r\n", payload_state_to_str(g_ctx.state));
    }

    return protocol_printf(uart_fd, "%s %u\r\n",
                           payload_state_to_str(g_ctx.state),
                           g_ctx.current_frame_id);
}

static int handle_send(int uart_fd, const payload_command_t *cmd)
{
    if (g_ctx.state != STATE_IDLE) {
        protocol_printf(uart_fd, "ERR BUSY %s %u\r\n",
                        payload_state_to_str(g_ctx.state),
                        g_ctx.current_frame_id);
        return -1;
    }

    if (cmd->size == 0 || cmd->size > PAYLOAD_MAX_FRAME_SIZE) {
        protocol_printf(uart_fd, "RX_FAIL %u SIZE\r\n", cmd->frame_id);
        return -1;
    }

    char path[256];
    snprintf(path,sizeof path,PAYLOAD_INBOX_DIR "/frame_%u.jpg",cmd->frame_id);
    if(access(path,F_OK)==0) {
        protocol_printf(uart_fd,"ERR %u DUPLICATE\r\n",cmd->frame_id);
        return -1;
    }
    payload_frame_info_t frame;
    memset(&frame, 0, sizeof(frame));

    set_state(STATE_RX_IMAGE, cmd->frame_id);

    if (protocol_printf(uart_fd, "READY\r\n") != 0) {
        set_state(STATE_IDLE, 0);
        return -1;
    }

    int rc = frame_store_receive_jpeg(uart_fd,
                                      cmd->frame_id,
                                      cmd->size,
                                      cmd->crc32,
                                      &frame);
    if (rc == 0) {
        protocol_printf(uart_fd, "RX_OK %u\r\n", cmd->frame_id);
    } else {
        set_state(STATE_IDLE, 0);
        if (rc == 1) {
            protocol_printf(uart_fd, "RX_FAIL %u CRC\r\n", cmd->frame_id);
        } else if (rc == -2) {
            protocol_printf(uart_fd, "RX_FAIL %u SIZE\r\n", cmd->frame_id);
        } else {
            protocol_printf(uart_fd, "RX_FAIL %u IO\r\n", cmd->frame_id);
        }
        return -1;
    }

    set_state(STATE_PROCESSING, cmd->frame_id);
    protocol_printf(uart_fd, "PROCESSING %u\r\n", cmd->frame_id);

    payload_result_info_t result;
    memset(&result, 0, sizeof(result));

    rc = process_frame_run(cmd->frame_id, &result);
    if (rc != 0) {
        set_state(STATE_IDLE, 0);
        if (rc == -1) {
            protocol_printf(uart_fd, "PROCESS_FAIL %u FORMAT\r\n", cmd->frame_id);
        } else {
            protocol_printf(uart_fd, "PROCESS_FAIL %u IO\r\n", cmd->frame_id);
        }
        return -1;
    }

    g_ctx.last_result_frame_id = cmd->frame_id;
    set_state(STATE_RESULT_READY, cmd->frame_id);
    protocol_printf(uart_fd, "RESULT_READY %u\r\n", cmd->frame_id);
    return 0;
}

static int handle_get_result_info(int uart_fd, const payload_command_t *cmd)
{
    if (g_ctx.state == STATE_PROCESSING && g_ctx.current_frame_id == cmd->frame_id) {
        protocol_printf(uart_fd, "RESULT_INFO %u PROCESSING 0 00000000\r\n", cmd->frame_id);
        return 0;
    }

    payload_result_info_t result;
    memset(&result, 0, sizeof(result));

    if (result_store_query(cmd->frame_id, &result) != 0) {
        protocol_printf(uart_fd, "ERR %u NO_RESULT\r\n", cmd->frame_id);
        return -1;
    }

    protocol_printf(uart_fd, "RESULT_INFO %u READY %u %08X\r\n",
                    cmd->frame_id,
                    result.size,
                    result.crc32);
    return 0;
}

static int handle_get_result(int uart_fd, const payload_command_t *cmd)
{
    payload_result_info_t result;
    memset(&result, 0, sizeof(result));

    if (result_store_query(cmd->frame_id, &result) != 0) {
        protocol_printf(uart_fd, "ERR %u NO_RESULT\r\n", cmd->frame_id);
        return -1;
    }

    set_state(STATE_SENDING_RESULT, cmd->frame_id);

    if (protocol_printf(uart_fd, "RESULT_READY %u %u %08X\r\n",
                        cmd->frame_id,
                        result.size,
                        result.crc32) != 0) {
        set_state(STATE_RESULT_READY, cmd->frame_id);
        return -1;
    }

    char line[PAYLOAD_LINE_BUF_SZ];
    int rc = protocol_read_line_timeout(uart_fd,
                                        line,
                                        sizeof(line),
                                        PAYLOAD_DEFAULT_RESULT_TIMEOUT_MS);
    if (rc <= 0) {
        set_state(STATE_RESULT_READY, cmd->frame_id);
        protocol_printf(uart_fd, "ERR %u RESULT_READY_TIMEOUT\r\n", cmd->frame_id);
        return -1;
    }

    payload_command_t ready_cmd = protocol_parse_command(line);
    if (ready_cmd.type != CMD_READY) {
        set_state(STATE_RESULT_READY, cmd->frame_id);
        protocol_printf(uart_fd, "ERR %u EXPECTED_READY\r\n", cmd->frame_id);
        return -1;
    }

    if (result_store_send_raw(uart_fd, &result) != 0) {
        set_state(STATE_RESULT_READY, cmd->frame_id);
        protocol_printf(uart_fd, "ERR %u RESULT_SEND_IO\r\n", cmd->frame_id);
        return -1;
    }

    rc = protocol_read_line_timeout(uart_fd,
                                    line,
                                    sizeof(line),
                                    PAYLOAD_DEFAULT_RESULT_TIMEOUT_MS);
    if (rc <= 0) {
        set_state(STATE_RESULT_READY, cmd->frame_id);
        protocol_printf(uart_fd, "ERR %u RESULT_ACK_TIMEOUT\r\n", cmd->frame_id);
        return -1;
    }

    payload_command_t ack = protocol_parse_command(line);
    if (ack.type != CMD_RESULT_RX_OK || ack.frame_id != cmd->frame_id) {
        set_state(STATE_RESULT_READY, cmd->frame_id);
        protocol_printf(uart_fd, "ERR %u BAD_RESULT_ACK\r\n", cmd->frame_id);
        return -1;
    }

    set_state(STATE_IDLE, 0);
    protocol_printf(uart_fd, "IDLE\r\n");
    return 0;
}

static int handle_command(int uart_fd, const char *line)
{
    payload_command_t cmd = protocol_parse_command(line);

    switch (cmd.type) {
    case CMD_PING:
        return protocol_printf(uart_fd, "PONG\r\n");

    case CMD_STATUS:
        return send_status(uart_fd);

    case CMD_SEND:
        return handle_send(uart_fd, &cmd);

    case CMD_GET_RESULT_INFO:
        return handle_get_result_info(uart_fd, &cmd);

    case CMD_GET_RESULT:
        return handle_get_result(uart_fd, &cmd);

    case CMD_ENTER_UPDATE_MODE:
        protocol_printf(uart_fd,"ERR BENCH_ONLY\r\n");
        return 0;

    case CMD_READY:
    case CMD_RESULT_RX_OK:
        return protocol_printf(uart_fd, "ERR UNEXPECTED\r\n");

    case CMD_UNKNOWN:
    default:
        return protocol_printf(uart_fd, "ERR\r\n");
    }
}

int main(int argc,char **argv)
{
    int uart_fd = open(argc==2 ? argv[1] : PAYLOAD_UART_DEV, O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (uart_fd < 0) {
        perror("open ttyPS0");
        return 1;
    }

    if (protocol_configure_uart(uart_fd) != 0) {
        close(uart_fd);
        return 1;
    }

    if (frame_store_ensure_dirs() != 0) {
        close(uart_fd);
        return 1;
    }

    set_state(STATE_IDLE, 0);

    if (protocol_write_all(uart_fd, "PAYLOAD_READY\r\n", 15) != 0) {
        close(uart_fd);
        return 1;
    }

    char line[PAYLOAD_LINE_BUF_SZ];

    for (;;) {
        int rc = protocol_read_line(uart_fd, line, sizeof(line));
        if (rc < 0) {
            if (rc == -2) {
                protocol_printf(uart_fd, "ERR LINE_TOO_LONG\r\n");
                continue;
            }
            perror("read line");
            break;
        }
        if (rc == 0) {
            continue;
        }

        handle_command(uart_fd, line);
    }

    close(uart_fd);
    return 0;
}
