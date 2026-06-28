#include "process_frame.h"
#include "backend_dummy.h"
#include "backend_pl.h"
#include "frame_store.h"

#include <stdio.h>
#include <string.h>

static void build_frame_path(uint32_t frame_id, char *path, size_t path_sz)
{
    snprintf(path, path_sz, PAYLOAD_INBOX_DIR "/frame_%u.jpg", frame_id);
}

int process_frame_run(uint32_t frame_id, payload_result_info_t *result_out)
{
    payload_frame_info_t frame;
    memset(&frame, 0, sizeof(frame));

    frame.frame_id = frame_id;
    build_frame_path(frame_id, frame.path, sizeof(frame.path));

    /*
     * For now this is only a lightweight JPEG sanity check.
     * Later this is where decode + preprocessing should be inserted.
     */
    if (frame_store_validate_jpeg_markers(frame.path) != 0) {
        return -1;
    }

    payload_snn_output_t output;
    memset(&output, 0, sizeof(output));

#ifdef USE_PL_BACKEND
    if (backend_pl_run(&frame, &output) != 0) {
        backend_pl_free_output(&output);
        return -2;
    }
#else
    if (backend_dummy_run(&frame, &output) != 0) {
        backend_dummy_free_output(&output);
        return -2;
    }
#endif

    int rc = result_store_save_output(&frame, &output, result_out);

#ifdef USE_PL_BACKEND
    backend_pl_free_output(&output);
#else
    backend_dummy_free_output(&output);
#endif

    if (rc != 0) {
        return -3;
    }

    return 0;
}
