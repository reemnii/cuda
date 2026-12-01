// app.h - shared declarations for the main program, verification and benchmark
// Owner: Asmaa (main.cu, verify.cu, benchmark.cu)
//
// Pipeline (same order as Reem's cpu_benchmark.c):
//     load -> nearest-neighbor resize -> brightness (+BRIGHTNESS) -> 3x3 box blur -> save
#ifndef APP_H
#define APP_H

#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>

// Reem's CPU code is plain C, so tell the C++ compiler not to mangle the names.
extern "C" {
#include "image_io.h"
#include "cpu.h"
}

// ---------------------------------------------------------------------------
// Settings shared by every experiment (keep identical to cpu_benchmark.c)
// ---------------------------------------------------------------------------
#define BRIGHTNESS 10   // same offset as cpu_benchmark.c
#define RUNS       5    // timed runs per configuration (median is reported)
#define WARMUP     1    // untimed runs before the timed runs

// ---------------------------------------------------------------------------
// Kernel launchers written by teammates
// ---------------------------------------------------------------------------
// Shahd (cuda_brightness.cu, cuda_resize.cu)
cudaError_t launch_brightness(const unsigned char *src, unsigned char *dst,
                              int width, int height, int offset, dim3 block);
cudaError_t launch_resize(const unsigned char *src, unsigned char *dst,
                          int sw, int sh, int dw, int dh, dim3 block);
// Sara (cuda_blur.cu) - AGREED SIGNATURE, same style as Shahd's launchers.
// src and dst are separate device buffers; the caller handles transfers and sync.
cudaError_t launch_blur(const unsigned char *src, unsigned char *dst,
                        int width, int height, dim3 block);

// ---------------------------------------------------------------------------
// Error checking
// ---------------------------------------------------------------------------
#define CUDA_CHECK(call) do {                                              \
    cudaError_t err_ = (call);                                             \
    if (err_ != cudaSuccess) {                                             \
        fprintf(stderr, "CUDA error %s:%d: %s\n", __FILE__, __LINE__,      \
                cudaGetErrorString(err_));                                 \
        exit(1);                                                           \
    }                                                                      \
} while (0)

// ---------------------------------------------------------------------------
// main.cu - the CPU and GPU pipelines
// ---------------------------------------------------------------------------
typedef struct {
    double kernel_ms;   // CUDA events: resize + brightness + blur kernels only
    double device_ms;   // host clock: H2D copy + kernels + sync + D2H copy
} GpuTimes;

double now_seconds(void);

// CPU pipeline on buffers already in memory. Intermediate buffers are optional
// (pass NULL); verification uses them to find which stage is wrong.
int cpu_process(const unsigned char *in, int sw, int sh,
                unsigned char *out, int dw, int dh,
                unsigned char *resized_out, unsigned char *bright_out);

// GPU pipeline on buffers already in host memory: allocate, copy in, run the
// three kernels, copy out, free. Intermediates are optional (NULL = skip).
int gpu_process(const unsigned char *in, int sw, int sh,
                unsigned char *out, int dw, int dh, dim3 block,
                GpuTimes *times,
                unsigned char *resized_out, unsigned char *bright_out);

// Full application runs: timing starts BEFORE loading and stops AFTER saving.
int cpu_full_app(const char *in_path, const char *out_path,
                 int dw, int dh, double *seconds);
int gpu_full_app(const char *in_path, const char *out_path,
                 int dw, int dh, dim3 block, double *seconds, GpuTimes *times);

void print_gpu_info(FILE *f);

// ---------------------------------------------------------------------------
// verify.cu - pixel-by-pixel correctness checks
// ---------------------------------------------------------------------------
typedef struct {
    long long mismatches;          // number of differing bytes
    int first_x, first_y, first_c; // location of the first mismatch
    int cpu_val, gpu_val;          // values at the first mismatch
    int max_diff;                  // largest absolute difference
} VerifyResult;

VerifyResult compare_buffers(const unsigned char *cpu, const unsigned char *gpu,
                             int width, int height);

// Runs CPU and GPU on the same image, compares every byte of every stage.
// Returns 1 if all three stages match exactly, 0 otherwise.
int verify_pipeline(const Image *input, int dw, int dh, dim3 block, int verbose);

// Built-in tests on synthetic images, including sizes that do not divide
// evenly by 16x16 or 32x8 blocks. Returns 1 if all pass.
int verify_selftest(void);

// Deterministic synthetic test image (caller frees image->data).
int make_test_image(Image *image, int width, int height, unsigned seed);

// ---------------------------------------------------------------------------
// benchmark.cu - performance evaluation
// ---------------------------------------------------------------------------
// paths == NULL / count == 0 -> generate three synthetic resolutions.
int run_benchmark(const char **paths, int count, const char *csv_path);

#endif
