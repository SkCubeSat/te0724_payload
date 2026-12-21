#include "frame_store.h"
#include "crc32.h"

#include <errno.h>
#include <poll.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int ensure_dir(const char *path)
{
    struct stat st;

    if (stat(path, &st) == 0) {
        if (S_ISDIR(st.st_mode)) {
            return 0;
        }
        errno = ENOTDIR;
        return -1;
    }

    if (mkdir(path, 0755) != 0 && errno != EEXIST) {
        return -1;
    }

    return 0;
}

int frame_store_ensure_dirs(void)
{
    if (ensure_dir(PAYLOAD_DATA_DIR) != 0) {
        perror("mkdir /data");
        return -1;
    }
    if (ensure_dir(PAYLOAD_INBOX_DIR) != 0) {
        perror("mkdir /data/inbox");
        return -1;
    }
    if (ensure_dir(PAYLOAD_RESULTS_DIR) != 0) {
        perror("mkdir /data/results");
        return -1;
    }
    if (ensure_dir(PAYLOAD_TMP_DIR) != 0) {
        perror("mkdir /data/tmp");
        return -1;
    }
    if (ensure_dir(PAYLOAD_LOGS_DIR) != 0) {
        perror("mkdir /data/logs");
        return -1;
    }
    return 0;
}

static int recv_exact_to_fd(int uart_fd,
                            int out_fd,
                            uint32_t total_size,
                            uint32_t expected_crc,
                            uint32_t *actual_crc_out)
{
    uint8_t buf[PAYLOAD_IO_BUF_SZ];
    uint32_t remaining = total_size;
    uint32_t crc = 0;

    int first=1;
    while (remaining > 0) {
        size_t want = remaining > sizeof(buf) ? sizeof(buf) : remaining;
        size_t got = 0;

        while (got < want) {
            struct pollfd p={.fd=uart_fd,.events=POLLIN};
            int rd=poll(&p,1,10000);
            if(rd<0 && errno==EINTR) continue;
            if(rd<=0 || !(p.revents&POLLIN)) return -1;
            ssize_t n = read(uart_fd, buf + got, want - got);
            if (n < 0) {
                if (errno == EINTR) {
                    continue;
                }
                perror("read payload image");
                return -1;
            }
            if (!n) return -1;
            /* A valid JPEG begins with FF D8. Consume pending CRLF tail. */
            if(first && buf[0]=='\n') {
                memmove(buf,buf+1,(size_t)--n);
            }
            first=0;
            got += (size_t)n;
        }

        size_t written = 0;
        while (written < got) {
            ssize_t n = write(out_fd, buf + written, got - written);
            if (n < 0) {
                if (errno == EINTR) {
                    continue;
                }
                perror("write image file");
                return -2;
            }
            written += (size_t)n;
        }

        crc = crc32_update(crc, buf, got);
        remaining -= (uint32_t)got;
    }

    *actual_crc_out = crc;
    return (crc == expected_crc) ? 0 : 1;
}

int frame_store_receive_jpeg(int uart_fd,
                             uint32_t frame_id,
                             uint32_t total_size,
                             uint32_t expected_crc,
                             payload_frame_info_t *frame_out)
{
    char tmp_path[256];
    char final_path[256];

    if (frame_out == NULL) {
        return -1;
    }

    if (total_size == 0 || total_size > PAYLOAD_MAX_FRAME_SIZE) {
        return -2;
    }

    if (frame_store_ensure_dirs() != 0) {
        return -3;
    }

    snprintf(tmp_path, sizeof(tmp_path), PAYLOAD_INBOX_DIR "/frame_%u.jpg.tmp", frame_id);
    snprintf(final_path, sizeof(final_path), PAYLOAD_INBOX_DIR "/frame_%u.jpg", frame_id);

    int out_fd = open(tmp_path, O_CREAT | O_TRUNC | O_WRONLY, 0644);
    if (out_fd < 0) {
        perror("open image tmp file");
        return -4;
    }

    uint32_t actual_crc = 0;
    int rc = recv_exact_to_fd(uart_fd, out_fd, total_size, expected_crc, &actual_crc);

    if (fsync(out_fd) != 0) {
        rc=-1;
    }
    close(out_fd);

    if (rc != 0) {
        unlink(tmp_path);
        return rc; /* 1 means CRC fail, negative means IO/protocol fail */
    }

    if (rename(tmp_path, final_path) != 0) {
        perror("rename image tmp file");
        unlink(tmp_path);
        return -5;
    }

    frame_out->frame_id = frame_id;
    frame_out->size = total_size;
    frame_out->crc32 = actual_crc;
    snprintf(frame_out->path, sizeof(frame_out->path), "%s", final_path);

    return 0;
}

int frame_store_validate_jpeg_markers(const char *path)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        return -1;
    }

    uint8_t soi[2];
    ssize_t n = read(fd, soi, sizeof(soi));
    if (n != (ssize_t)sizeof(soi)) {
        close(fd);
        return -2;
    }

    if (soi[0] != 0xFF || soi[1] != 0xD8) {
        close(fd);
        return -3;
    }

    off_t end = lseek(fd, -2, SEEK_END);
    if (end < 0) {
        close(fd);
        return -4;
    }

    uint8_t eoi[2];
    n = read(fd, eoi, sizeof(eoi));
    close(fd);

    if (n != (ssize_t)sizeof(eoi)) {
        return -5;
    }

    if (eoi[0] != 0xFF || eoi[1] != 0xD9) {
        return -6;
    }

    return 0;
}
