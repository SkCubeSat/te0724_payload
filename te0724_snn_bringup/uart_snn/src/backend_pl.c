#include "backend_pl.h"
#include "crc32.h"
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <errno.h>
#include <string.h>

/* Run the same standalone ARM executable used for the camera regression.
   Fatal JPEG errors or worker failures must not terminate the UART loop. */
static int worker(const char *mode, const char *in, const char *out)
{
    pid_t pid=fork();
    if(pid<0) return -1;
    if(pid==0) {
        alarm(30);
        execl("./snn_infer","snn_infer",mode,in,out,(char *)NULL);
        _exit(127);
    }
    int status;
    while(waitpid(pid,&status,0)<0) if(errno!=EINTR) return -1;
    if(WIFEXITED(status) && WEXITSTATUS(status)==0) return 0;
    fprintf(stderr,"Worker %s failed (wait status %d)\n",mode,status);
    return -1;
}
int backend_pl_init(void) {return access("./snn_infer",X_OK);}
int backend_pl_run(const payload_frame_info_t *frame,payload_snn_output_t *output)
{
    char dir[]=PAYLOAD_TMP_DIR "/job.XXXXXX";
    if(!frame || !output || backend_pl_init() || !mkdtemp(dir)) return -1;
    char rgb[256],mask[256];
    snprintf(rgb,sizeof rgb,"%s/in.rgb",dir);
    snprintf(mask,sizeof mask,"%s/out.mask",dir);
    int rc=-1;
    if(worker("decode",frame->path,rgb)) {rc=-2; goto done;}
    if(worker("rgb",rgb,mask)) goto done;
    FILE *f=fopen(mask,"rb");
    if(!f) goto done;
    uint8_t *p=malloc(PAYLOAD_RESULT_SIZE);
    if(p && fread(p,1,PAYLOAD_RESULT_SIZE,f)==PAYLOAD_RESULT_SIZE &&
       fgetc(f)==EOF && !ferror(f)) {
        *output=(payload_snn_output_t){
            .frame_id=frame->frame_id,.width=64,.height=48,
            .size=PAYLOAD_RESULT_SIZE,.crc32=crc32_compute(p,PAYLOAD_RESULT_SIZE),
            .format="mask1_row_major_lsb0_cloud1",.backend="zynq_snn_t10",.data=p
        };
        rc=0;
    } else free(p);
    fclose(f);
done:
    unlink(rgb); unlink(mask); rmdir(dir);
    return rc;
}
void backend_pl_free_output(payload_snn_output_t *o) {if(o){free(o->data);o->data=NULL;}}
