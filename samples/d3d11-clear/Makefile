CC = x86_64-w64-mingw32-gcc
CFLAGS = -municode -O2 -Wall
LDLIBS = -ld3d11 -ldxgi -luser32 -lgdi32

.PHONY: all clean

all: d3d11-clear.exe

d3d11-clear.exe: main.c
	$(CC) $(CFLAGS) -o $@ main.c $(LDLIBS)

clean:
	rm -f d3d11-clear.exe
