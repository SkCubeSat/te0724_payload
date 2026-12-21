#include "protocol.h"

#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/select.h>
#include <termios.h>
#include <unistd.h>

#ifndef B115200
#error "B115200 is not available on this platform"
#endif

static int read_one_char_timeout(int fd, char *ch, int timeout_ms)
{
    for (;;) {
        fd_set rfds;
        FD_ZERO(&rfds);
        FD_SET(fd, &rfds);

        struct timeval tv;
        struct timeval *tv_ptr = NULL;
        if (timeout_ms >= 0) {
            tv.tv_sec = timeout_ms / 1000;
            tv.tv_usec = (timeout_ms % 1000) * 1000;
            tv_ptr = &tv;
        }

        int rc = select(fd + 1, &rfds, NULL, NULL, tv_ptr);
        if (rc < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        if (rc == 0) {
            return 0; /* timeout */
        }

        ssize_t n = read(fd, ch, 1);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        if (n == 0) {
            continue;
        }
        return 1;
    }
}

int protocol_configure_uart(int fd)
{
    struct termios tty;

    if (tcgetattr(fd, &tty) != 0) {
        perror("tcgetattr");
        return -1;
    }

    cfmakeraw(&tty);
    cfsetispeed(&tty, B115200);
    cfsetospeed(&tty, B115200);

    tty.c_cflag |= (CLOCAL | CREAD);
    tty.c_cflag &= ~CSTOPB;
    tty.c_cflag &= ~CRTSCTS;
    tty.c_cflag &= ~PARENB;
    tty.c_cflag &= ~CSIZE;
    tty.c_cflag |= CS8;

    tty.c_cc[VMIN] = 1;
    tty.c_cc[VTIME] = 0;

    if (tcsetattr(fd, TCSANOW, &tty) != 0) {
        perror("tcsetattr");
        return -1;
    }

    tcflush(fd, TCIOFLUSH);
    return 0;
}

int protocol_write_all(int fd, const void *buf, size_t len)
{
    const uint8_t *p = (const uint8_t *)buf;

    while (len > 0) {
        ssize_t n = write(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            perror("write");
            return -1;
        }
        p += n;
        len -= (size_t)n;
    }

    return 0;
}

int protocol_printf(int fd, const char *fmt, ...)
{
    char buf[256];
    va_list ap;

    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);

    if (n < 0) {
        return -1;
    }
    if ((size_t)n >= sizeof(buf)) {
        return -1;
    }

    return protocol_write_all(fd, buf, (size_t)n);
}

int protocol_read_line_timeout(int fd, char *line, size_t line_sz, int timeout_ms)
{
    size_t used = 0;

    if (line_sz == 0) {
        return -1;
    }

    for (;;) {
        char ch = '\0';
        int rc = read_one_char_timeout(fd, &ch, timeout_ms);
        if (rc <= 0) {
            return rc; /* 0 timeout, -1 error */
        }

        if (ch == '\r' || ch == '\n') {
            if (used == 0) {
                continue;
            }
            line[used] = '\0';
            return 1;
        }

        if (used < line_sz - 1) {
            line[used++] = ch;
        } else {
            line[0] = '\0';
            return -2;
        }
    }
}

int protocol_read_line(int fd, char *line, size_t line_sz)
{
    return protocol_read_line_timeout(fd, line, line_sz, -1);
}

void protocol_strip_crlf(char *line)
{
    size_t n = strlen(line);
    while (n > 0 && (line[n - 1] == '\r' || line[n - 1] == '\n')) {
        line[n - 1] = '\0';
        n--;
    }
}

payload_command_t protocol_parse_command(const char *line)
{
    payload_command_t cmd;
    memset(&cmd, 0, sizeof(cmd));
    cmd.type = CMD_UNKNOWN;

    if (strcmp(line, "PING") == 0) {
        cmd.type = CMD_PING;
        return cmd;
    }
    if (strcmp(line, "STATUS") == 0) {
        cmd.type = CMD_STATUS;
        return cmd;
    }
    if (strcmp(line, "READY") == 0) {
        cmd.type = CMD_READY;
        return cmd;
    }
    if (strcmp(line, "ENTER_UPDATE_MODE") == 0) {
        cmd.type = CMD_ENTER_UPDATE_MODE;
        return cmd;
    }

    unsigned int frame_id = 0;
    unsigned int size = 0;
    unsigned int crc = 0;

    if (sscanf(line, "SEND %u %u %x", &frame_id, &size, &crc) == 3) {
        cmd.type = CMD_SEND;
        cmd.frame_id = (uint32_t)frame_id;
        cmd.size = (uint32_t)size;
        cmd.crc32 = (uint32_t)crc;
        return cmd;
    }

    if (sscanf(line, "GET_RESULT_INFO %u", &frame_id) == 1) {
        cmd.type = CMD_GET_RESULT_INFO;
        cmd.frame_id = (uint32_t)frame_id;
        return cmd;
    }

    if (sscanf(line, "GET_RESULT %u", &frame_id) == 1) {
        cmd.type = CMD_GET_RESULT;
        cmd.frame_id = (uint32_t)frame_id;
        return cmd;
    }

    if (sscanf(line, "RESULT_RX_OK %u", &frame_id) == 1) {
        cmd.type = CMD_RESULT_RX_OK;
        cmd.frame_id = (uint32_t)frame_id;
        return cmd;
    }

    return cmd;
}
