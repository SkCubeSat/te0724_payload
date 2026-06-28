#ifndef BACKEND_PL_H
#define BACKEND_PL_H

#include "payload_common.h"

/*
 * Future real PL/SNN backend.
 * Keep this API stable so payload-uart.c and process_frame.c do not need to change.
 */
int backend_pl_init(void);
int backend_pl_run(const payload_frame_info_t *frame, payload_snn_output_t *output);
void backend_pl_free_output(payload_snn_output_t *output);

#endif /* BACKEND_PL_H */
