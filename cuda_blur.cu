#include "cuda_blur.cuh"

__global__ void blurKernel(const unsigned char *src,
                           unsigned char *dst,
                           int width, int height) {
    int col = blockIdx.x * blockDim.x + threadIdx.x;
    int row = blockIdx.y * blockDim.y + threadIdx.y;

    if (col >= width || row >= height)
        return;

    for (int c = 0; c < 3; ++c) {
        int sum = 0;
        for (int dy = -1; dy <= 1; ++dy) {
            for (int dx = -1; dx <= 1; ++dx) {
                int y = row + dy;
                int x = col + dx;
                if (y < 0) y = 0;
                if (y >= height) y = height - 1;
                if (x < 0) x = 0;
                if (x >= width) x = width - 1;
                sum += src[(y * width + x) * 3 + c];
            }
        }
        dst[(row * width + col) * 3 + c] =
            (unsigned char)((sum + 4) / 9);
    }
}

cudaError_t launch_blur(const unsigned char *src,
                        unsigned char *dst,
                        int width, int height, dim3 block) {
    dim3 grid((width + block.x - 1) / block.x,
              (height + block.y - 1) / block.y);
    blurKernel<<<grid, block>>>(src, dst, width, height);
    return cudaGetLastError();
}
