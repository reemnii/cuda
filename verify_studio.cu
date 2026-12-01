#include <cuda_runtime.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

extern "C" {
#include "cpu.h"
#include "image_io.h"
}

cudaError_t launch_brightness(
    const unsigned char *, unsigned char *,
    int, int, int, dim3);

#define CUDA(call) do { \
    cudaError_t e = (call); \
    if (e != cudaSuccess) { \
        fprintf(stderr, "%s\n", cudaGetErrorString(e)); \
        exit(1); \
    } \
} while (0)

bool compare(const unsigned char *actual,
             const unsigned char *expected,
             size_t bytes) {
    size_t mismatches = 0;

    for (size_t i = 0; i < bytes; i++)
        if (actual[i] != expected[i])
            mismatches++;

    printf("%s | Mismatched channels: %zu/%zu\n",
           mismatches == 0 ? "PASS" : "FAIL",
           mismatches, bytes);

    return mismatches == 0;
}

int main() {
    const char *sizes[] = {"small", "medium", "large"};
    dim3 blocks[] = {dim3(16,16), dim3(32,8)};
    int passed = 0, total = 0;

    for (const char *size : sizes) {
        char input_path[256], reference_path[256];

        snprintf(input_path, sizeof(input_path),
                 "dataset/%s.ppm", size);

        snprintf(reference_path, sizeof(reference_path),
                 "reference_outputs/studio_brightness_%s.ppm",
                 size);

        Image input = {}, expected = {};

        if (load_ppm(input_path, &input) == 0 ||
            load_ppm(reference_path, &expected) == 0) {
            fprintf(stderr, "Image loading failed\n");
            return 1;
        }

        if (input.width != expected.width ||
            input.height != expected.height) {
            fprintf(stderr, "Resolution mismatch\n");
            return 1;
        }

        size_t bytes = (size_t)input.width * input.height * 3;
        std::vector<unsigned char> output(bytes);

        printf("\n%s image (%dx%d)\n",
               size, input.width, input.height);

        cpu_brightness(input.data, output.data(),
                       input.width, input.height, 10);

        printf("CPU vs Studio: ");
        passed += compare(output.data(), expected.data, bytes);
        total++;

        unsigned char *src, *dst;

        CUDA(cudaMalloc((void **)&src, bytes));
        CUDA(cudaMalloc((void **)&dst, bytes));

        CUDA(cudaMemcpy(src, input.data, bytes,
                        cudaMemcpyHostToDevice));

        for (dim3 block : blocks) {
            CUDA(launch_brightness(src, dst,
                 input.width, input.height, 10, block));

            CUDA(cudaDeviceSynchronize());

            CUDA(cudaMemcpy(output.data(), dst, bytes,
                            cudaMemcpyDeviceToHost));

            printf("GPU %ux%u vs Studio: ", block.x, block.y);
            passed += compare(output.data(), expected.data, bytes);
            total++;
        }

        CUDA(cudaFree(src));
        CUDA(cudaFree(dst));

        free_image(&input);
        free_image(&expected);
    }

    printf("\nFINAL RESULT: %d/%d checks passed\n", passed, total);

    return passed == total ? 0 : 1;
}
