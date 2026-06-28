#ifndef FRAME_STORE_H
#define FRAME_STORE_H

#include "payload_common.h"

#include <stdint.h>

int frame_store_ensure_dirs(void);
int frame_store_receive_jpeg(int uart_fd,
                             uint32_t frame_id,
                             uint32_t total_size,
                             uint32_t expected_crc,
                             payload_frame_info_t *frame_out);
int frame_store_validate_jpeg_markers(const char *path);

#endif /* FRAME_STORE_H */
