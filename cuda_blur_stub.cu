// cuda_blur_stub.cu - TEMPORARY stand-in for Sara's cuda_blur.cu
//
// It only copies the input so the rest of the program builds and runs.
// Verification WILL report the blur stage as FAIL until Sara's real kernel
// replaces this file. Delete this file (and remove it from build.bat /
// build.sh) once cuda_blur.cu is in the repo.

#include <cuda_runtime.h>
#include <stdio.h>

cudaError_t launch_blur(const unsigned char *src, unsigned char *dst,
                        int width, int height, dim3 block) {
    static int warned = 0;
    if (!warned) {
        fprintf(stderr, "[stub] launch_blur is a placeholder copy, not a blur.\n");
        warned = 1;
    }
    (void)block;
    return cudaMemcpy(dst, src, (size_t)width * height * 3, cudaMemcpyDeviceToDevice);
}
