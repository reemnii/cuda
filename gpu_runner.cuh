#ifndef GPU_RUNNER_CUH
#define GPU_RUNNER_CUH

#include <cuda_runtime.h>

typedef struct {
    float kernel_ms;
    double total_ms;
} GpuTiming;

void gpuWarmUp(void);
void gpuPrintInfo(void);

unsigned char *gpuAlloc(size_t bytes);
void gpuUpload(unsigned char *d_dst, const unsigned char *h_src, size_t bytes);
void gpuDownload(unsigned char *h_dst, const unsigned char *d_src, size_t bytes);
void gpuFree(unsigned char *d_ptr);

void gpuRunBlur(const unsigned char *h_src, unsigned char *h_dst,
                int width, int height, dim3 block, GpuTiming *t);

#endif
