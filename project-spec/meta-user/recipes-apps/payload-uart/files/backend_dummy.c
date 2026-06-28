#include "backend_dummy.h"
#include "crc32.h"

#include <stdlib.h>
#include <string.h>

int backend_dummy_run(const payload_frame_info_t *frame, payload_snn_output_t *output)
{
    if (frame == NULL || output == NULL) {
        return -1;
    }

    memset(output, 0, sizeof(*output));

    output->frame_id = frame->frame_id;
    output->width = PAYLOAD_RESULT_WIDTH;
    output->height = PAYLOAD_RESULT_HEIGHT;
    output->bytes_per_pixel = PAYLOAD_RESULT_BPP;
    output->size = PAYLOAD_RESULT_SIZE;
    output->format = "rgba8_placeholder";
    output->backend = "backend_dummy";
    output->data = calloc(1, output->size);
    if (output->data == NULL) {
        return -2;
    }

    /*
     * Deterministic placeholder output.
     * This gives a visible 8x8 checkerboard and makes GET_RESULT testable before PL exists.
     */
    for (uint32_t y = 0; y < output->height; y++) {
        for (uint32_t x = 0; x < output->width; x++) {
            uint32_t idx = (y * output->width + x) * output->bytes_per_pixel;
            uint8_t v = (((x / 8u) + (y / 8u) + frame->frame_id) % 2u) ? 0x00u : 0xFFu;

            output->data[idx + 0] = v;
            output->data[idx + 1] = v;
            output->data[idx + 2] = v;
            output->data[idx + 3] = 0xFFu;
        }
    }

    output->crc32 = crc32_compute(output->data, output->size);
    return 0;
}

void backend_dummy_free_output(payload_snn_output_t *output)
{
    if (output != NULL) {
        free(output->data);
        output->data = NULL;
    }
}
