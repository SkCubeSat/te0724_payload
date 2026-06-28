#ifndef BACKEND_DUMMY_H
#define BACKEND_DUMMY_H

#include "payload_common.h"

int backend_dummy_run(const payload_frame_info_t *frame, payload_snn_output_t *output);
void backend_dummy_free_output(payload_snn_output_t *output);

#endif /* BACKEND_DUMMY_H */
