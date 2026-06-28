APP := payload-uart

SRCS := \
	payload-uart.c \
	payload_common.c \
	protocol.c \
	frame_store.c \
	process_frame.c \
	backend_dummy.c \
	backend_pl.c \
	result_store.c \
	crc32.c

OBJS := $(SRCS:.c=.o)

CC ?= gcc
CFLAGS ?= -O2 -Wall -Wextra
CFLAGS += -std=c11 -D_DEFAULT_SOURCE
LDFLAGS ?=

all: $(APP)

$(APP): $(OBJS)
	$(CC) $(LDFLAGS) -o $@ $(OBJS)

%.o: %.c
	$(CC) $(CFLAGS) -c $< -o $@

clean:
	rm -f $(APP) $(OBJS)

install: $(APP)
	install -d $(DESTDIR)/usr/bin
	install -m 0755 $(APP) $(DESTDIR)/usr/bin/$(APP)

.PHONY: all clean install
