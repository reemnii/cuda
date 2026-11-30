
CC = gcc
CFLAGS = -std=c17 -Wall -Wextra -O2
LDLIBS = -lm

.PHONY: all cpu test clean

all: cpu

cpu: cpu_benchmark

cpu_benchmark: cpu.c cpu.h image_io.c image_io.h cpu_benchmark.c
	$(CC) $(CFLAGS) cpu.c image_io.c cpu_benchmark.c -o $@ $(LDLIBS)

test_brightness: cpu.c cpu.h test_brightness.c
	$(CC) $(CFLAGS) cpu.c test_brightness.c -o $@ $(LDLIBS)

test_resize: cpu.c cpu.h test_resize.c
	$(CC) $(CFLAGS) cpu.c test_resize.c -o $@ $(LDLIBS)

test_blur: cpu.c cpu.h test_blur.c
	$(CC) $(CFLAGS) cpu.c test_blur.c -o $@ $(LDLIBS)

test_image_io: image_io.c image_io.h test_image_io.c
	$(CC) $(CFLAGS) image_io.c test_image_io.c -o $@

test: test_brightness test_resize test_blur test_image_io
	./test_brightness
	./test_resize
	./test_blur
	./test_image_io

clean:
	rm -f cpu_benchmark test_brightness test_resize test_blur test_image_io
