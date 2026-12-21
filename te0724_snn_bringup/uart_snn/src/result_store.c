#include "result_store.h"
#include "crc32.h"
#include "frame_store.h"
#include "protocol.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int write_full_fd(int fd, const uint8_t *data, size_t size)
{
    size_t written = 0;
    while (written < size) {
        ssize_t n = write(fd, data + written, size - written);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        written += (size_t)n;
    }
    return 0;
}

static int save_binary_tmp_then_rename(const char *tmp_path,
                                       const char *final_path,
                                       const uint8_t *data,
                                       uint32_t size)
{
    int fd = open(tmp_path, O_CREAT | O_TRUNC | O_WRONLY, 0644);
    if (fd < 0) {
        perror("open result tmp");
        return -1;
    }

    if (write_full_fd(fd, data, size) != 0) {
        perror("write result tmp");
        close(fd);
        unlink(tmp_path);
        return -2;
    }

    if (fsync(fd) != 0) {
        close(fd); unlink(tmp_path); return -2;
    }

    close(fd);

    if (rename(tmp_path, final_path) != 0) {
        perror("rename result tmp");
        unlink(tmp_path);
        return -3;
    }

    return 0;
}

static int save_metadata_tmp_then_rename(const char *tmp_path,
                                         const char *final_path,
                                         const payload_frame_info_t *frame,
                                         const payload_snn_output_t *output,
                                         uint32_t crc32)
{
    int fd = open(tmp_path, O_CREAT | O_TRUNC | O_WRONLY, 0644);
    if (fd < 0) {
        perror("open result metadata tmp");
        return -1;
    }

    char json[1024];
    int n = snprintf(json, sizeof(json),
        "{\n"
        "  \"frame_id\": %u,\n"
        "  \"input\": \"%s\",\n"
        "  \"result\": \"%s/frame_%u_mask.bin\",\n"
        "  \"width\": %u,\n"
        "  \"height\": %u,\n"
        "  \"bits_per_pixel\": %u,\n"
        "  \"size\": %u,\n"
        "  \"format\": \"%s\",\n"
        "  \"crc32\": \"%08X\",\n"
        "  \"backend\": \"%s\",\n"
        "  \"status\": \"ok\"\n"
        "}\n",
        frame->frame_id,
        frame->path,
        PAYLOAD_RESULTS_DIR,
        frame->frame_id,
        output->width,
        output->height,
        PAYLOAD_RESULT_BITS,
        output->size,
        output->format ? output->format : "unknown",
        crc32,
        output->backend ? output->backend : "unknown");

    if (n < 0 || (size_t)n >= sizeof(json)) {
        close(fd);
        unlink(tmp_path);
        return -2;
    }

    if (write_full_fd(fd, (const uint8_t *)json, (size_t)n) != 0) {
        perror("write result metadata tmp");
        close(fd);
        unlink(tmp_path);
        return -3;
    }

    if (fsync(fd) != 0) {
        close(fd); unlink(tmp_path); return -3;
    }

    close(fd);

    if (rename(tmp_path, final_path) != 0) {
        perror("rename result metadata tmp");
        unlink(tmp_path);
        return -4;
    }

    return 0;
}

int result_store_save_output(const payload_frame_info_t *frame,
                             const payload_snn_output_t *output,
                             payload_result_info_t *result_out)
{
    if (frame == NULL || output == NULL || output->data == NULL || result_out == NULL) {
        return -1;
    }

    if (frame_store_ensure_dirs() != 0) {
        return -2;
    }

    char result_tmp[256];
    char result_final[256];
    char meta_tmp[256];
    char meta_final[256];

    snprintf(result_tmp, sizeof(result_tmp), PAYLOAD_RESULTS_DIR "/frame_%u_mask.bin.tmp", frame->frame_id);
    snprintf(result_final, sizeof(result_final), PAYLOAD_RESULTS_DIR "/frame_%u_mask.bin", frame->frame_id);
    snprintf(meta_tmp, sizeof(meta_tmp), PAYLOAD_RESULTS_DIR "/frame_%u_meta.json.tmp", frame->frame_id);
    snprintf(meta_final, sizeof(meta_final), PAYLOAD_RESULTS_DIR "/frame_%u_meta.json", frame->frame_id);

    if (save_binary_tmp_then_rename(result_tmp, result_final, output->data, output->size) != 0) {
        return -3;
    }

    uint32_t crc = 0;
    if (crc32_file(result_final, &crc) != 0 || crc != output->crc32) {
        return -4;
    }

    if (save_metadata_tmp_then_rename(meta_tmp, meta_final, frame, output, crc) != 0) {
        return -5;
    }

    result_out->frame_id = frame->frame_id;
    result_out->size = output->size;
    result_out->crc32 = crc;
    snprintf(result_out->path, sizeof(result_out->path), "%s", result_final);

    return 0;
}

int result_store_query(uint32_t frame_id, payload_result_info_t *result_out)
{
    if (result_out == NULL) {
        return -1;
    }

    char path[256];
    snprintf(path, sizeof(path), PAYLOAD_RESULTS_DIR "/frame_%u_mask.bin", frame_id);

    struct stat st;
    if (stat(path, &st) != 0) {
        return -2;
    }
    if (!S_ISREG(st.st_mode)) {
        return -3;
    }
    if (st.st_size != PAYLOAD_RESULT_SIZE) {
        return -4;
    }

    uint32_t crc = 0;
    if (crc32_file(path, &crc) != 0) {
        return -5;
    }

    result_out->frame_id = frame_id;
    result_out->size = (uint32_t)st.st_size;
    result_out->crc32 = crc;
    snprintf(result_out->path, sizeof(result_out->path), "%s", path);

    return 0;
}

int result_store_send_raw(int uart_fd, const payload_result_info_t *result)
{
    if (result == NULL) {
        return -1;
    }

    int fd = open(result->path, O_RDONLY);
    if (fd < 0) {
        perror("open result for send");
        return -2;
    }

    uint8_t buf[PAYLOAD_IO_BUF_SZ];
    for (;;) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            perror("read result for send");
            close(fd);
            return -3;
        }
        if (n == 0) {
            break;
        }
        if (protocol_write_all(uart_fd, buf, (size_t)n) != 0) {
            close(fd);
            return -4;
        }
    }

    close(fd);
    return 0;
}
