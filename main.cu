// main.cu - main program connecting the CPU and GPU pipelines
// Owner: Asmaa
//
// Usage:
//   app info                                         print GPU model
//   app verify                                       self-test on synthetic images
//   app verify <in.ppm> <out_w> <out_h>              verify one image (both block shapes)
//   app run <in.ppm> <cpu_out.ppm> <gpu_out.ppm> <out_w> <out_h> [16x16|32x8]
//   app bench [results.csv] [img1.ppm img2.ppm img3.ppm]
//
// Build: see build.bat (Windows) or build.sh (Linux).

#include "app.h"
#include <chrono>
#include <string.h>

double now_seconds(void) {
    using namespace std::chrono;
    return duration<double>(steady_clock::now().time_since_epoch()).count();
}

// ---------------------------------------------------------------------------
// CPU pipeline (calls Reem's functions in cpu.c)
// ---------------------------------------------------------------------------
int cpu_process(const unsigned char *in, int sw, int sh,
                unsigned char *out, int dw, int dh,
                unsigned char *resized_out, unsigned char *bright_out) {
    size_t bytes = (size_t)dw * dh * 3;
    unsigned char *resized = resized_out ? resized_out : (unsigned char *)malloc(bytes);
    unsigned char *bright  = bright_out  ? bright_out  : (unsigned char *)malloc(bytes);
    if (!resized || !bright) {
        if (!resized_out) free(resized);
        if (!bright_out) free(bright);
        return 0;
    }
    cpu_resize(in, resized, sw, sh, dw, dh);
    cpu_brightness(resized, bright, dw, dh, BRIGHTNESS);
    cpu_blur(bright, out, dw, dh);
    if (!resized_out) free(resized);
    if (!bright_out) free(bright);
    return 1;
}

// ---------------------------------------------------------------------------
// GPU pipeline (calls Shahd's and Sara's launchers)
// ---------------------------------------------------------------------------
int gpu_process(const unsigned char *in, int sw, int sh,
                unsigned char *out, int dw, int dh, dim3 block,
                GpuTimes *times,
                unsigned char *resized_out, unsigned char *bright_out) {
    size_t in_bytes  = (size_t)sw * sh * 3;
    size_t out_bytes = (size_t)dw * dh * 3;
    unsigned char *d_in, *d_resized, *d_bright, *d_out;
    cudaEvent_t k_start, k_stop;

    // Separate buffers for every stage: the blur must never read and write
    // the same buffer.
    CUDA_CHECK(cudaMalloc(&d_in, in_bytes));
    CUDA_CHECK(cudaMalloc(&d_resized, out_bytes));
    CUDA_CHECK(cudaMalloc(&d_bright, out_bytes));
    CUDA_CHECK(cudaMalloc(&d_out, out_bytes));
    CUDA_CHECK(cudaEventCreate(&k_start));
    CUDA_CHECK(cudaEventCreate(&k_stop));

    double t0 = now_seconds();                       // device interval starts
    CUDA_CHECK(cudaMemcpy(d_in, in, in_bytes, cudaMemcpyHostToDevice));

    CUDA_CHECK(cudaEventRecord(k_start));            // kernel-only interval
    CUDA_CHECK(launch_resize(d_in, d_resized, sw, sh, dw, dh, block));
    CUDA_CHECK(launch_brightness(d_resized, d_bright, dw, dh, BRIGHTNESS, block));
    CUDA_CHECK(launch_blur(d_bright, d_out, dw, dh, block));
    CUDA_CHECK(cudaEventRecord(k_stop));
    CUDA_CHECK(cudaEventSynchronize(k_stop));
    CUDA_CHECK(cudaGetLastError());                  // catch errors inside kernels

    CUDA_CHECK(cudaMemcpy(out, d_out, out_bytes, cudaMemcpyDeviceToHost));
    double t1 = now_seconds();                       // device interval ends

    if (times) {
        float k_ms = 0.0f;
        CUDA_CHECK(cudaEventElapsedTime(&k_ms, k_start, k_stop));
        times->kernel_ms = k_ms;
        times->device_ms = (t1 - t0) * 1000.0;
    }

    // Intermediate copies are only requested by verification (never timed).
    if (resized_out)
        CUDA_CHECK(cudaMemcpy(resized_out, d_resized, out_bytes, cudaMemcpyDeviceToHost));
    if (bright_out)
        CUDA_CHECK(cudaMemcpy(bright_out, d_bright, out_bytes, cudaMemcpyDeviceToHost));

    CUDA_CHECK(cudaEventDestroy(k_start));
    CUDA_CHECK(cudaEventDestroy(k_stop));
    CUDA_CHECK(cudaFree(d_in));
    CUDA_CHECK(cudaFree(d_resized));
    CUDA_CHECK(cudaFree(d_bright));
    CUDA_CHECK(cudaFree(d_out));
    return 1;
}

// ---------------------------------------------------------------------------
// Full application runs. Same boundary as cpu_benchmark.c:
// start before load_ppm, stop after save_ppm and freeing memory.
// ---------------------------------------------------------------------------
int cpu_full_app(const char *in_path, const char *out_path,
                 int dw, int dh, double *seconds) {
    Image input = {0, 0, NULL}, output = {0, 0, NULL};
    double start = now_seconds();

    if (!load_ppm(in_path, &input)) return 0;
    output.width = dw;
    output.height = dh;
    output.data = (unsigned char *)malloc((size_t)dw * dh * 3);
    if (!output.data) { free_image(&input); return 0; }

    int ok = cpu_process(input.data, input.width, input.height,
                         output.data, dw, dh, NULL, NULL)
             && save_ppm(out_path, &output);

    free_image(&input);
    free_image(&output);
    *seconds = now_seconds() - start;
    return ok;
}

int gpu_full_app(const char *in_path, const char *out_path,
                 int dw, int dh, dim3 block, double *seconds, GpuTimes *times) {
    Image input = {0, 0, NULL}, output = {0, 0, NULL};
    double start = now_seconds();

    if (!load_ppm(in_path, &input)) return 0;
    output.width = dw;
    output.height = dh;
    output.data = (unsigned char *)malloc((size_t)dw * dh * 3);
    if (!output.data) { free_image(&input); return 0; }

    int ok = gpu_process(input.data, input.width, input.height,
                         output.data, dw, dh, block, times, NULL, NULL)
             && save_ppm(out_path, &output);

    free_image(&input);
    free_image(&output);
    *seconds = now_seconds() - start;
    return ok;
}

void print_gpu_info(FILE *f) {
    int dev = 0, runtime = 0, driver = 0;
    cudaDeviceProp p;
    CUDA_CHECK(cudaGetDevice(&dev));
    CUDA_CHECK(cudaGetDeviceProperties(&p, dev));
    cudaRuntimeGetVersion(&runtime);
    cudaDriverGetVersion(&driver);
    fprintf(f, "GPU: %s (compute %d.%d, %d SMs, %.0f MB)\n",
            p.name, p.major, p.minor, p.multiProcessorCount,
            p.totalGlobalMem / (1024.0 * 1024.0));
    fprintf(f, "CUDA runtime %d.%d, driver %d.%d\n",
            runtime / 1000, (runtime % 1000) / 10, driver / 1000, (driver % 1000) / 10);
}

// ---------------------------------------------------------------------------
static int parse_block(const char *s, dim3 *block) {
    if (strcmp(s, "16x16") == 0) { *block = dim3(16, 16); return 1; }
    if (strcmp(s, "32x8") == 0)  { *block = dim3(32, 8);  return 1; }
    return 0;
}

static void usage(const char *prog) {
    fprintf(stderr,
        "Usage:\n"
        "  %s info\n"
        "  %s verify\n"
        "  %s verify <in.ppm> <out_w> <out_h>\n"
        "  %s run <in.ppm> <cpu_out.ppm> <gpu_out.ppm> <out_w> <out_h> [16x16|32x8]\n"
        "  %s bench [results.csv] [img1.ppm img2.ppm img3.ppm]\n",
        prog, prog, prog, prog, prog);
}

int main(int argc, char **argv) {
    if (argc < 2) { usage(argv[0]); return 1; }

    // One-time CUDA context creation, done before any timing in every mode.
    // This is the one-time setup excluded from the measurements.
    CUDA_CHECK(cudaFree(0));

    if (strcmp(argv[1], "info") == 0) {
        print_gpu_info(stdout);
        return 0;
    }

    if (strcmp(argv[1], "verify") == 0) {
        if (argc == 2) return verify_selftest() ? 0 : 1;
        if (argc != 5) { usage(argv[0]); return 1; }
        Image in = {0, 0, NULL};
        if (!load_ppm(argv[2], &in)) { fprintf(stderr, "Cannot load %s\n", argv[2]); return 1; }
        int dw = atoi(argv[3]), dh = atoi(argv[4]);
        int ok = verify_pipeline(&in, dw, dh, dim3(16, 16), 1)
               & verify_pipeline(&in, dw, dh, dim3(32, 8), 1);
        free_image(&in);
        printf("%s\n", ok ? "ALL PASS" : "FAILED");
        return ok ? 0 : 1;
    }

    if (strcmp(argv[1], "run") == 0) {
        if (argc != 7 && argc != 8) { usage(argv[0]); return 1; }
        dim3 block(16, 16);
        if (argc == 8 && !parse_block(argv[7], &block)) {
            fprintf(stderr, "Block must be 16x16 or 32x8\n");
            return 1;
        }
        int dw = atoi(argv[5]), dh = atoi(argv[6]);
        double cpu_s, gpu_s;
        GpuTimes gt;
        if (!cpu_full_app(argv[2], argv[3], dw, dh, &cpu_s)) { fprintf(stderr, "CPU run failed\n"); return 1; }
        if (!gpu_full_app(argv[2], argv[4], dw, dh, block, &gpu_s, &gt)) { fprintf(stderr, "GPU run failed\n"); return 1; }
        printf("CPU full app: %.6f s\n", cpu_s);
        printf("GPU full app: %.6f s  (block %ux%u, kernels %.3f ms, transfers+kernels %.3f ms)\n",
               gpu_s, block.x, block.y, gt.kernel_ms, gt.device_ms);
        printf("Single run, no warm-up: use 'bench' for the reported numbers.\n");
        return 0;
    }

    if (strcmp(argv[1], "bench") == 0) {
        const char *csv = argc >= 3 ? argv[2] : "results.csv";
        const char **paths = argc >= 4 ? (const char **)(argv + 3) : NULL;
        int count = argc >= 4 ? argc - 3 : 0;
        return run_benchmark(paths, count, csv) ? 0 : 1;
    }

    usage(argv[0]);
    return 1;
}
