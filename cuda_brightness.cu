#include <cuda_runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <vector>
#include <algorithm>

cudaError_t launch_resize(const unsigned char *, unsigned char *, int, int, int, int, dim3);

// One thread adjusts all three channels of one RGB pixel.
__global__ void brightness_kernel(const unsigned char *src, unsigned char *dst,
                                  int width, int height, int offset) {
    int x = blockIdx.x * blockDim.x + threadIdx.x;
    int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= width || y >= height) return;
    size_t i = ((size_t)y * width + x) * 3;
    for (int c = 0; c < 3; ++c) {
        int v = (int)src[i + c] + offset;
        dst[i + c] = (unsigned char)(v < 0 ? 0 : v > 255 ? 255 : v);
    }
}

cudaError_t launch_brightness(const unsigned char *src, unsigned char *dst,
                              int width, int height, int offset, dim3 block) {
    if (!src || !dst || width <= 0 || height <= 0 || offset < -255 || offset > 255 ||
        !block.x || !block.y || block.z != 1) return cudaErrorInvalidValue;
    dim3 grid((width - 1) / block.x + 1, (height - 1) / block.y + 1);
    brightness_kernel<<<grid, block>>>(src, dst, width, height, offset);
    return cudaGetLastError();
}

#define CUDA(call) do { cudaError_t e = (call); if (e != cudaSuccess) { \
    fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, cudaGetErrorString(e)); exit(1); \
} } while (0)

// Compare with the same scalar formulas used by cpu.c, including rounding and edges.
static void reference(const std::vector<unsigned char>& in, std::vector<unsigned char>& out,
                      int sw, int sh, int dw, int dh, bool resize, int offset) {
    for (int y = 0; y < dh; ++y) for (int x = 0; x < dw; ++x) {
        int ix = x, iy = y;
        if (resize) {
            float sx = (x + 0.5f) * sw / dw - 0.5f;
            float sy = (y + 0.5f) * sh / dh - 0.5f;
            ix = std::max(0, std::min(sw - 1, (int)roundf(sx)));
            iy = std::max(0, std::min(sh - 1, (int)roundf(sy)));
        }
        for (int c = 0; c < 3; ++c) {
            int value = in[((size_t)iy * sw + ix) * 3 + c] + (resize ? 0 : offset);
            out[((size_t)y * dw + x) * 3 + c] = (unsigned char)std::max(0, std::min(255, value));
        }
    }
}

static cudaError_t launch(bool resize, const unsigned char *src, unsigned char *dst,
                          int sw, int sh, int dw, int dh, int offset, dim3 block) {
    return resize ? launch_resize(src, dst, sw, sh, dw, dh, block)
                  : launch_brightness(src, dst, sw, sh, offset, block);
}

static void run_case(FILE *csv, const char *label, bool resize, int sw, int sh,
                     int dw, int dh, int offset, dim3 block, int repetitions, bool measure) {
    size_t src_bytes = (size_t)sw * sh * 3, dst_bytes = (size_t)dw * dh * 3;
    std::vector<unsigned char> input(src_bytes), expected(dst_bytes), actual(dst_bytes);
    for (size_t i = 0; i < src_bytes; ++i) input[i] = (unsigned char)((i * 37 + i / 7 + 19) % 256);
    reference(input, expected, sw, sh, dw, dh, resize, offset);
    unsigned char *src = NULL, *dst = NULL;
    CUDA(cudaMalloc((void **)&src, src_bytes)); CUDA(cudaMalloc((void **)&dst, dst_bytes));
    CUDA(cudaMemcpy(src, input.data(), src_bytes, cudaMemcpyHostToDevice));
    CUDA(launch(resize, src, dst, sw, sh, dw, dh, offset, block));
    CUDA(cudaDeviceSynchronize());
    CUDA(cudaMemcpy(actual.data(), dst, dst_bytes, cudaMemcpyDeviceToHost));
    if (actual != expected) {
        size_t i = 0; while (i < dst_bytes && actual[i] == expected[i]) ++i;
        fprintf(stderr, "FAIL %s %ux%u: byte %zu expected %u got %u\n", label,
                block.x, block.y, i, (unsigned)expected[i], (unsigned)actual[i]); exit(1);
    }
    printf("PASS %s %ux%u (%dx%d -> %dx%d)\n", label, block.x, block.y, sw, sh, dw, dh);
    if (measure) {
        for (int i = 0; i < 10; ++i) CUDA(launch(resize, src, dst, sw, sh, dw, dh, offset, block));
        CUDA(cudaDeviceSynchronize());
        cudaEvent_t start, stop; CUDA(cudaEventCreate(&start)); CUDA(cudaEventCreate(&stop));
        std::vector<float> times;
        for (int i = 0; i < repetitions; ++i) {
            CUDA(cudaEventRecord(start));
            CUDA(launch(resize, src, dst, sw, sh, dw, dh, offset, block));
            CUDA(cudaEventRecord(stop)); CUDA(cudaEventSynchronize(stop));
            float ms; CUDA(cudaEventElapsedTime(&ms, start, stop)); times.push_back(ms);
        }
        std::sort(times.begin(), times.end());
        float median = repetitions % 2 ? times[repetitions / 2] :
            (times[repetitions / 2 - 1] + times[repetitions / 2]) / 2;
        fprintf(csv, "%s,%ux%u,%d,%d,%d,%d,%d,%.6f\n", label, block.x, block.y,
                sw, sh, dw, dh, repetitions, median);
        printf("  median kernel time: %.6f ms (%d runs)\n", median, repetitions);
        CUDA(cudaEventDestroy(start)); CUDA(cudaEventDestroy(stop));
    }
    CUDA(cudaFree(src)); CUDA(cudaFree(dst));
}

int main(void) {
    cudaDeviceProp prop; int device; CUDA(cudaGetDevice(&device)); CUDA(cudaGetDeviceProperties(&prop, device));
    printf("GPU: %s\n", prop.name);
    // Keep results in a temporary file until every correctness check succeeds.
    FILE *csv = fopen("cuda_timings.tmp", "w");
    if (!csv) { perror("cuda_timings.tmp"); return 1; }
    fprintf(csv, "operation,block,source_width,source_height,output_width,output_height,runs,median_ms\n");
    dim3 blocks[] = {dim3(16, 16), dim3(32, 8)};
    for (int b = 0; b < 2; ++b) {
        // Non-divisible dimensions exercise bounds checks; negative offsets exercise lower saturation.
        run_case(csv, "brightness", false, 37, 19, 37, 19, -200, blocks[b], 0, false);
        run_case(csv, "brightness", false, 37, 19, 37, 19, 255, blocks[b], 0, false);
        run_case(csv, "resize", true, 7, 5, 19, 13, 0, blocks[b], 0, false);
        run_case(csv, "resize", true, 19, 13, 7, 5, 0, blocks[b], 0, false);
        run_case(csv, "brightness", false, 1920, 1080, 1920, 1080, 10, blocks[b], 100, true);
        run_case(csv, "resize", true, 1920, 1080, 1280, 720, 0, blocks[b], 100, true);
    }
    if (fclose(csv)) { perror("cuda_timings.csv"); return 1; }
    // Windows rename does not replace an existing file.
    remove("cuda_timings.csv");
    if (rename("cuda_timings.tmp", "cuda_timings.csv")) { perror("rename timing results"); return 1; }
    puts("Results written to cuda_timings.csv");
    return 0;
}
