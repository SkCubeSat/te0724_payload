#define _FILE_OFFSET_BITS 64
#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <time.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <unistd.h>
#include <inttypes.h>

#include <jpeglib.h>
#include <sys/stat.h>
struct sample {
    uint8_t rgb[9216];

};

static void fail(const char *message) {
    fprintf(stderr, "%s\n", message);
    exit(1);
}

static uint64_t now_ns(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) { perror("clock"); exit(1); }
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

static volatile uint32_t *gpio;
static uint32_t readback(void) {
    __sync_synchronize();
    uint32_t word = gpio[2];
    __sync_synchronize();
    return word;
}

static void send_word(uint32_t word) {
    gpio[0] = word;
    (void)readback();  // Order the write before the hold interval.
    uint64_t until = now_ns()+1000;
    while (now_ns()<until) {}
}

static uint32_t page(uint32_t word) {
    send_word(word);
    return readback();
}

static void load_bytes(const char *path, uint8_t *data, size_t n) {
    FILE *f=fopen(path,"rb");
    if (!f) { perror(path); exit(1); }
    if (fread(data,1,n,f)!=n || fgetc(f)!=EOF || ferror(f)) fail("Bad vector length");
    fclose(f);
}

static uint32_t checksum(const uint8_t *data, size_t n) {
    uint32_t crc=UINT32_MAX;
    for (size_t i=0;i<n;i++) {
        crc ^= data[i];
        for (int j=0;j<8;j++) crc=(crc>>1)^((crc&1)?0xedb88320u:0);
    }
    return ~crc;
}

static void save(const char *, const uint8_t *, size_t);
static uint32_t replay(const struct sample *s, const char *label, const char *output) {
    uint32_t status=readback();
    if ((status>>16)!=0x5346 || (status&6)) {
        fprintf(stderr,"Unexpected status %08" PRIX32 "\n",status);
        fail("Expected idle full-frame bridge on page zero");
    }
    unsigned next=((status>>8)+1)&255;
    send_word(0xf0000000);
    send_word(0);
    for (unsigned p=0;p<3072;p++) {
        const uint8_t *v=&s->rgb[p*3];
        send_word(((1u+(p&1))<<28) | v[0] | (v[1]<<8) | (v[2]<<16));
    }
    uint32_t counts=page(0x80000000);
    status=page(0);
    if ((counts&65535)!=9216 || (status&4)) fail("RGB loading failed");
    send_word(0x30000000u | 1568);
    send_word(0);
    uint64_t deadline=now_ns()+10000000000ULL;
    for (;;) {
        status=readback();
        if ((status>>16)!=0x5346 || (status&4)) fail("Bridge fault");
        if (((status>>8)&255)==next && (status&3)==1) break;
        if (now_ns()>deadline) fail("Inference timeout");
        struct timespec pause={0,100000};
        nanosleep(&pause,NULL);
    }
    counts=page(0x80000000);
    uint32_t cycles=page(0x50000000);
    uint32_t low=page(0x60000000);
    uint32_t high=page(0x70000000);
    int64_t score=((int64_t)(high&255)<<32) | low;
    if (score >= (1LL<<39)) score-=1LL<<40;
    uint8_t mask[384];
    for (unsigned i=0;i<sizeof mask;i++) mask[i]=(uint8_t)page(0x40000000u|i);
    send_word(0);
    printf("%s job=%u ticks=%u cycles=%u score=%" PRId64 " CRC32=%08" PRIX32 "\n",
           label,next,high>>8,cycles,score,checksum(mask,sizeof mask));
    if (counts!=0x01802400 || high>>8!=10 || !cycles) fail("Invalid output counters");
    save(output,mask,sizeof mask);
    return cycles;
}

static void save(const char *path,const uint8_t *data,size_t len) {
    FILE *out=fopen(path,"wbx");
    if (!out) { perror(path); exit(1); }
    int ok=fwrite(data,1,len,out)==len;
    if (fclose(out) || !ok) { unlink(path); fail("Output failed"); }
}

// Full-frame box bins. No EXIF rotation, stretch to 4:3.
static void decode(const char *path,uint8_t *rgb) {
    FILE *f=fopen(path,"rb");
    if (!f) { perror(path); exit(1); }
    struct stat st;
    if (fstat(fileno(f),&st) || !S_ISREG(st.st_mode) || st.st_size<=0 ||
        st.st_size>16777216) fail("Require regular JPEG up to 16 MiB");
    struct jpeg_decompress_struct c={0};
    struct jpeg_error_mgr err;
    c.err=jpeg_std_error(&err);
    jpeg_create_decompress(&c);
    jpeg_stdio_src(&c,f);
    jpeg_read_header(&c,TRUE);
    unsigned w=c.image_width,h=c.image_height;
    if (w<64 || h<48 || w>8192 || h>8192 || w*h>16000000 ||
        c.num_components>3 || c.progressive_mode || jpeg_has_multiple_scans(&c))
        fail("Use single-scan sequential JPEG, 64x48 or larger, max 16 MP, RGB/YCbCr/gray");
    c.out_color_space=JCS_RGB;
    c.dct_method=JDCT_ISLOW;
    jpeg_start_decompress(&c);
    if (c.output_components!=3 || c.output_width!=w || c.output_height!=h) fail("JPEG format");
    JSAMPLE *row=malloc(3*w*sizeof *row);
    if (!row) fail("Out of memory");
    for (unsigned y=0;y<48;y++) {
        uint32_t sum[192]={0};
        unsigned end=(y+1)*h/48;
        while (c.output_scanline<end) {
            if (jpeg_read_scanlines(&c,&row,1)!=1) fail("Short JPEG");
            for (unsigned x=0;x<64;x++)
                for (unsigned i=x*w/64;i<(x+1)*w/64;i++)
                    for (unsigned k=0;k<3;k++) sum[3*x+k]+=row[3*i+k];
        }
        for (unsigned x=0;x<64;x++) {
            unsigned n=(end-y*h/48)*((x+1)*w/64-x*w/64);
            for (unsigned k=0;k<3;k++) rgb[192*y+3*x+k]=(sum[3*x+k]+n/2)/n;
        }
    }
    free(row);
    if (!jpeg_finish_decompress(&c) || err.num_warnings || ferror(f)) fail("Damaged JPEG");
    jpeg_destroy_decompress(&c);
    fclose(f);
    printf("Decoded %ux%u -> 64x48 RGB CRC32=%08" PRIX32 "\n",w,h,checksum(rgb,9216));
}

int main(int argc,char **argv) {
    struct sample s;
    if (argc==4 && !strcmp(argv[1],"decode")) {
        decode(argv[2],s.rgb);
        save(argv[3],s.rgb,9216);
        return 0;
    }
    if (argc!=4 || strcmp(argv[1],"rgb"))
        fail("Usage: snn_infer decode input.jpg fresh.rgb | rgb input.rgb fresh.mask");
    load_bytes(argv[2],s.rgb,9216);
    if (access(argv[3],F_OK)==0) fail("Use a fresh output filename");
    int lock=open("replay.lock",O_CREAT|O_RDWR|O_NOFOLLOW,0600);
    if (lock<0 || flock(lock,LOCK_EX|LOCK_NB)) fail("Cannot acquire replay lock");
    int fd=open("/dev/mem",O_RDWR|O_SYNC);
    if (fd<0) { perror("/dev/mem"); return 1; }
    gpio=mmap(NULL,4096,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0x41200000);
    if (gpio==MAP_FAILED) { perror("mmap"); return 1; }
    replay(&s,argv[2],argv[3]);
    munmap((void *)gpio,4096);
    close(fd);
    close(lock);
    return 0;
}
