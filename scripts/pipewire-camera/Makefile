CC ?= cc
PACKAGES := libpipewire-0.3 gstreamer-app-1.0 gstreamer-video-1.0
CFLAGS ?= -O2 -g
CFLAGS += -std=gnu11 -Wall -Wextra -Werror

camera-provider: camera-provider.c
	$(CC) $(CPPFLAGS) $(CFLAGS) $(shell pkg-config --cflags $(PACKAGES)) $< -o $@ $(LDFLAGS) $(shell pkg-config --libs $(PACKAGES))

.PHONY: clean
clean:
	rm -f camera-provider
