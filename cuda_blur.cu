#include "cuda_blur.cuh"

__global__ void blurKernel(const unsigned char *src, unsigned char *dst,
                           int width, int height) {
    int col = blockIdx.x * blockDim.x + threadIdx.x;
    int row = blockIdx.y * blockDim.y + threadIdx.y;

    if (col < width && row < height) {
        for (int c = 0; c < BLUR_CHANNELS; ++c) {
            int pixVal = 0;
            int pixels = 0;

            for (int dy = -BLUR_SIZE; dy <= BLUR_SIZE; ++dy) {
                for (int dx = -BLUR_SIZE; dx <= BLUR_SIZE; ++dx) {
                    int curRow = row + dy;
                    int curCol = col + dx;
                    if (curRow >= 0 && curRow < height &&
                        curCol >= 0 && curCol < width) {
                        pixVal += src[(curRow * width + curCol) * BLUR_CHANNELS + c];
                        ++pixels;
                    }
                }
            }
            dst[(row * width + col) * BLUR_CHANNELS + c] = (unsigned char)(pixVal / pixels);
        }
    }
}

cudaError_t launch_blur(const unsigned char *src, unsigned char *dst, int width, int height, dim3 block) {
    dim3 grid((width + block.x - 1) / block.x,
              (height + block.y - 1) / block.y);
    blurKernel<<<grid, block>>>(src, dst, width, height);
    return cudaGetLastError();
}
