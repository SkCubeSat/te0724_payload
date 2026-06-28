#include "backend_pl.h"

#include <errno.h>
#include <stdlib.h>
#include <string.h>

/*
 * Placeholder for future implementation.
 * Suggested later options:
 *   1. UIO + mmap for AXI-Lite control registers.
 *   2. /dev/mem mmap for early bring-up only.
 *   3. Kernel driver + ioctl for final clean integration.
 *   4. AXI DMA for bulk tensor/result movement.
 *
 * Expected future sequence inside backend_pl_run():
 *   decode/preprocessed tensor is available or generated before this call
 *   write input tensor to PL-accessible memory
 *   flush cache if required
 *   write START bit in AXI-Lite control register
 *   poll DONE or wait for interrupt
 *   invalidate cache if required
 *   copy output mask into output->data
 */

int backend_pl_init(void)
{
    return 0;
}

int backend_pl_run(const payload_frame_info_t *frame, payload_snn_output_t *output)
{
    (void)frame;
    (void)output;

    /* Not implemented yet. process_frame.c currently uses backend_dummy by default. */
    return -ENOSYS;
}

void backend_pl_free_output(payload_snn_output_t *output)
{
    if (output != NULL) {
        free(output->data);
        output->data = NULL;
    }
}
