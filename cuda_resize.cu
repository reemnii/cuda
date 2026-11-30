#include <cuda_runtime.h>
#include <math.h>

// One thread produces one RGB output pixel, using the CPU reference mapping.
__global__ void resize_kernel(const unsigned char *src, unsigned char *dst,
                              int sw, int sh, int dw, int dh) {
    int x = blockIdx.x * blockDim.x + threadIdx.x;
    int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= dw || y >= dh) return;
    float sx = (x + 0.5f) * sw / dw - 0.5f;
    float sy = (y + 0.5f) * sh / dh - 0.5f;
    int ix = max(0, min(sw - 1, (int)roundf(sx)));
    int iy = max(0, min(sh - 1, (int)roundf(sy)));
    size_t from = ((size_t)iy * sw + ix) * 3;
    size_t to = ((size_t)y * dw + x) * 3;
    for (int c = 0; c < 3; ++c) dst[to + c] = src[from + c];
}

// Buffers must be device allocations; caller owns synchronization and transfers.
cudaError_t launch_resize(const unsigned char *src, unsigned char *dst,
                          int sw, int sh, int dw, int dh, dim3 block) {
    if (!src || !dst || sw <= 0 || sh <= 0 || dw <= 0 || dh <= 0 ||
        !block.x || !block.y || block.z != 1) return cudaErrorInvalidValue;
    dim3 grid((dw - 1) / block.x + 1, (dh - 1) / block.y + 1);
    resize_kernel<<<grid, block>>>(src, dst, sw, sh, dw, dh);
    return cudaGetLastError();
}
