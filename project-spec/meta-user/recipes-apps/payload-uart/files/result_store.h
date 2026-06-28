#ifndef RESULT_STORE_H
#define RESULT_STORE_H

#include "payload_common.h"

#include <stdint.h>

typedef struct {
    uint32_t frame_id;
    uint32_t size;
    uint32_t crc32;
    char path[256];
} payload_result_info_t;

int result_store_save_output(const payload_frame_info_t *frame,
                             const payload_snn_output_t *output,
                             payload_result_info_t *result_out);
int result_store_query(uint32_t frame_id, payload_result_info_t *result_out);
int result_store_send_raw(int uart_fd, const payload_result_info_t *result);

#endif /* RESULT_STORE_H */
