#include <stdio.h>
#include <chrono>
#include "gpu_runner.cuh"
#include "cuda_blur.cuh"
#include "cuda_check.h"

void gpuWarmUp(void) {
    CUDA_CHECK(cudaFree(0));
}

void gpuPrintInfo(void) {
    int dev;
    cudaDeviceProp prop;
    CUDA_CHECK(cudaGetDevice(&dev));
    CUDA_CHECK(cudaGetDeviceProperties(&prop, dev));
    printf("GPU: %s | max threads per block: %d\n",
           prop.name, prop.maxThreadsPerBlock);
}

unsigned char *gpuAlloc(size_t bytes) {
    unsigned char *d_ptr = NULL;
    CUDA_CHECK(cudaMalloc((void **)&d_ptr, bytes));
    return d_ptr;
}

void gpuUpload(unsigned char *d_dst, const unsigned char *h_src, size_t bytes) {
    CUDA_CHECK(cudaMemcpy(d_dst, h_src, bytes, cudaMemcpyHostToDevice));
}

void gpuDownload(unsigned char *h_dst, const unsigned char *d_src, size_t bytes) {
    CUDA_CHECK(cudaMemcpy(h_dst, d_src, bytes, cudaMemcpyDeviceToHost));
}

void gpuFree(unsigned char *d_ptr) {
    CUDA_CHECK(cudaFree(d_ptr));
}

void gpuRunBlur(const unsigned char *h_src, unsigned char *h_dst,
                int width, int height, dim3 block, GpuTiming *t) {
    size_t bytes = (size_t)width * height * BLUR_CHANNELS;

    unsigned char *d_in  = gpuAlloc(bytes);
    unsigned char *d_out = gpuAlloc(bytes);

    cudaEvent_t start, stop;
    CUDA_CHECK(cudaEventCreate(&start));
    CUDA_CHECK(cudaEventCreate(&stop));

    auto t0 = std::chrono::high_resolution_clock::now();

    gpuUpload(d_in, h_src, bytes);

    CUDA_CHECK(cudaEventRecord(start));
    CUDA_CHECK(launch_blur(d_in, d_out, width, height, block));
    CUDA_CHECK(cudaEventRecord(stop));

    CUDA_CHECK(cudaDeviceSynchronize());

    gpuDownload(h_dst, d_out, bytes);

    auto t1 = std::chrono::high_resolution_clock::now();

    float kernel_ms = 0.0f;
    CUDA_CHECK(cudaEventElapsedTime(&kernel_ms, start, stop));

    if (t != NULL) {
        t->kernel_ms = kernel_ms;
        t->total_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
    }

    CUDA_CHECK(cudaEventDestroy(start));
    CUDA_CHECK(cudaEventDestroy(stop));
    gpuFree(d_in);
    gpuFree(d_out);
}
