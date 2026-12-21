#ifndef PROCESS_FRAME_H
#define PROCESS_FRAME_H

#include "payload_common.h"
#include "result_store.h"

int process_frame_run(uint32_t frame_id, payload_result_info_t *result_out);

#endif /* PROCESS_FRAME_H */
