#ifndef CUDA_BLUR_CUH
#define CUDA_BLUR_CUH

#include <cuda_runtime.h>

#define BLUR_SIZE 1
#define BLUR_CHANNELS 3

__global__ void blurKernel(const unsigned char *src, unsigned char *dst,
                           int width, int height);

cudaError_t launch_blur(const unsigned char *src, unsigned char *dst, int width, int height, dim3 block);

#endif
