#include "process_frame.h"
#include "backend_pl.h"
#include "frame_store.h"
#include <stdio.h>
int process_frame_run(uint32_t id,payload_result_info_t *result)
{
    payload_frame_info_t frame={.frame_id=id};
    snprintf(frame.path,sizeof frame.path,PAYLOAD_INBOX_DIR "/frame_%u.jpg",id);
    if(frame_store_validate_jpeg_markers(frame.path)) return -1;
    payload_snn_output_t out={0};
    int rc=backend_pl_run(&frame,&out);
    if(rc) return rc==-2 ? -1 : -2;
    rc=result_store_save_output(&frame,&out,result);
    backend_pl_free_output(&out);
    return rc ? -3 : 0;
}
