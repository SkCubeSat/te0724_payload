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

struct sample {
    uint8_t rgb[9216], mask[384];
    int64_t score;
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

static void load_sample(struct sample *s, const char *tag) {
    char path[32];
    snprintf(path,sizeof path,"%s.rgb",tag);
    load_bytes(path,s->rgb,sizeof s->rgb);
    snprintf(path,sizeof path,"%s.mask",tag);
    load_bytes(path,s->mask,sizeof s->mask);
    snprintf(path,sizeof path,"%s.score",tag);
    FILE *f=fopen(path,"r");
    if (!f || fscanf(f,"%" SCNd64,&s->score)!=1) fail("Missing score");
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

static uint32_t replay(const struct sample *s, const char *label) {
    uint32_t status=readback();
    if ((status>>16)!=0x5346 || (status&2)) {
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
    char path[32];
    snprintf(path,sizeof path,"%s.actual.bin",label);
    FILE *f=fopen(path,"wb");
    if (!f || fwrite(mask,1,sizeof mask,f)!=sizeof mask || fclose(f)) fail("Result write failed");
    if (counts!=0x01802400 || high>>8!=10 || !cycles || score!=s->score) fail("Counters or score differ");
    for (unsigned i=0;i<3072;i++) {
        if ((mask[i/8]^s->mask[i/8]) & (1u<<(i%8))) {
            fprintf(stderr,"Mismatch row=%u col=%u\n",i/64,i%64);
            exit(1);
        }
    }
    return cycles;
}

int main(int argc, char **argv) {
    if (argc!=3) fail("Use run.sh to select a verified device");
    struct sample a,b;
    load_sample(&a,"A");
    load_sample(&b,"B");
    if (checksum(a.mask,384)!=0x642b41df || a.score!=-1241 || !memcmp(a.mask,b.mask,384))
        fail("Bad A/B reference");
    int lock=open("replay.lock",O_CREAT|O_RDWR,0600);
    if (lock<0 || flock(lock,LOCK_EX|LOCK_NB)) fail("Cannot acquire replay lock");
    int fd=open(argv[1],O_RDWR|O_SYNC);
    if (fd<0) { perror(argv[1]); return 1; }
    off_t offset=strtoull(argv[2],NULL,0);
    gpio=mmap(NULL,4096,PROT_READ|PROT_WRITE,MAP_SHARED,fd,offset);
    if (gpio==MAP_FAILED) { perror("mmap"); return 1; }
    uint32_t first=replay(&a,"A1");
    replay(&b,"B");
    uint32_t last=replay(&a,"A2");
    if (first!=last || first!=16142786) fail("Frame 58 cycle count differs from U-Boot");
    puts("PASS Linux full-frame A-B-A");
    munmap((void *)gpio,4096);
    close(fd);
    close(lock);
    return 0;
}
