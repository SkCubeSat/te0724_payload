#include "crc32.h"
#include "payload_common.h"

#include <errno.h>
#include <fcntl.h>
#include <unistd.h>

uint32_t crc32_update(uint32_t crc, const uint8_t *data, size_t len)
{
    crc = ~crc;
    for (size_t i = 0; i < len; i++) {
        crc ^= data[i];
        for (int b = 0; b < 8; b++) {
            uint32_t mask = -(crc & 1u);
            crc = (crc >> 1) ^ (0xEDB88320u & mask);
        }
    }
    return ~crc;
}

uint32_t crc32_compute(const uint8_t *data, size_t len)
{
    return crc32_update(0, data, len);
}

int crc32_file(const char *path, uint32_t *crc_out)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        return -1;
    }

    uint8_t buf[PAYLOAD_IO_BUF_SZ];
    uint32_t crc = 0;

    for (;;) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            close(fd);
            return -2;
        }
        if (n == 0) {
            break;
        }
        crc = crc32_update(crc, buf, (size_t)n);
    }

    close(fd);
    *crc_out = crc;
    return 0;
}
