// benchmark.cu - performance evaluation
// Owner: Asmaa
//
// For each input resolution:
//   1. Verify CPU vs GPU for both block shapes (outside every timed interval).
//   2. Time the full CPU application (load -> resize -> brightness -> blur -> save),
//      WARMUP untimed runs then RUNS timed runs; report the median.
//   3. Same for the full GPU application with 16x16 and 32x8 blocks.
//   4. speedup = CPU median / GPU median (same workload, same timing boundary)
//      outputs/s = 1 / median (one output image per run)
//      MP/s      = megapixels / median, reported for INPUT and OUTPUT pixels
// Results go to stdout (Markdown table for the report) and a CSV file
// (data for Plot 2).

#include "app.h"
#include <string.h>

// Output size = input size x 3/4 (a reduction; the same rule for every input).
#define SCALE_NUM 3
#define SCALE_DEN 4

static int cmp_double(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

static double median(double *v, int n) {
    qsort(v, n, sizeof(double), cmp_double);
    return (n % 2) ? v[n / 2] : 0.5 * (v[n / 2 - 1] + v[n / 2]);
}

typedef struct {
    char   label[16];       // "CPU", "GPU 16x16", "GPU 32x8"
    double median_s;        // full application time
    double kernel_ms;       // median, GPU only
    double device_ms;       // median, GPU only
    double min_s, max_s;    // spread of the timed runs (shows stability)
    char   grid[24];        // launch configuration, e.g. "60x34"
    int    verified;        // GPU only: 1 if every byte matched
} RowResult;

static int time_cpu(const char *in, int dw, int dh, RowResult *r) {
    double t[RUNS], s;
    for (int i = 0; i < WARMUP; ++i)
        if (!cpu_full_app(in, "bench_cpu_out.ppm", dw, dh, &s)) return 0;
    for (int i = 0; i < RUNS; ++i)
        if (!cpu_full_app(in, "bench_cpu_out.ppm", dw, dh, &t[i])) return 0;
    strcpy(r->label, "CPU");
    r->median_s = median(t, RUNS);              // median() sorts t
    r->min_s = t[0];
    r->max_s = t[RUNS - 1];
    strcpy(r->grid, "-");
    r->kernel_ms = r->device_ms = 0.0;
    r->verified = 1;
    return 1;
}

static int time_gpu(const char *in, int dw, int dh, dim3 block, RowResult *r) {
    double t[RUNS], k[RUNS], d[RUNS], s;
    GpuTimes g;
    for (int i = 0; i < WARMUP; ++i)
        if (!gpu_full_app(in, "bench_gpu_out.ppm", dw, dh, block, &s, &g)) return 0;
    for (int i = 0; i < RUNS; ++i) {
        if (!gpu_full_app(in, "bench_gpu_out.ppm", dw, dh, block, &t[i], &g)) return 0;
        k[i] = g.kernel_ms;
        d[i] = g.device_ms;
    }
    snprintf(r->label, sizeof r->label, "GPU %ux%u", block.x, block.y);
    r->median_s = median(t, RUNS);              // median() sorts t
    r->min_s = t[0];
    r->max_s = t[RUNS - 1];
    // Same grid formula as Shahd's launchers: ceil(width/bx) x ceil(height/by)
    snprintf(r->grid, sizeof r->grid, "%ux%u",
             (unsigned)((dw - 1) / block.x + 1), (unsigned)((dh - 1) / block.y + 1));
    r->kernel_ms = median(k, RUNS);
    r->device_ms = median(d, RUNS);
    return 1;
}

int run_benchmark(const char **paths, int count, const char *csv_path) {
    // Default workload: three synthetic resolutions written to disk first
    // (generation is not timed; the timed runs load them from the file).
    static const int default_res[3][2] = { {1280, 720}, {1920, 1080}, {3840, 2160} };
    char generated[3][64];
    const char *default_paths[3];
    if (count == 0) {
        for (int i = 0; i < 3; ++i) {
            Image img = {0, 0, NULL};
            snprintf(generated[i], sizeof generated[i], "bench_%dx%d.ppm",
                     default_res[i][0], default_res[i][1]);
            if (!make_test_image(&img, default_res[i][0], default_res[i][1], 42u + i) ||
                !save_ppm(generated[i], &img)) {
                fprintf(stderr, "Cannot create %s\n", generated[i]);
                return 0;
            }
            free_image(&img);
            default_paths[i] = generated[i];
        }
        paths = default_paths;
        count = 3;
    }

    FILE *csv = fopen(csv_path, "w");
    if (!csv) { fprintf(stderr, "Cannot open %s\n", csv_path); return 0; }
    fprintf(csv, "input,in_w,in_h,out_w,out_h,version,median_s,speedup,outputs_per_s,"
                 "input_MPps,output_MPps,kernel_ms,transfer_plus_kernel_ms,block,grid,min_s,max_s,verified\n");

    print_gpu_info(stdout);
    printf("Pipeline: resize (x%d/%d) -> brightness %+d -> 3x3 box blur; "
           "%d warm-up + %d timed runs, median reported\n",
           SCALE_NUM, SCALE_DEN, BRIGHTNESS, WARMUP, RUNS);
    printf("Full application time: before load to after save. "
           "Excluded from both versions: CUDA context creation, verification.\n\n");
    printf("| Input | Output | Version | Grid | Median time (s) | Speedup | Outputs/s "
           "| MP/s (input) | MP/s (output) | Kernel (ms) | H2D+kernels+D2H (ms) | Correct |\n");
    printf("|---|---|---|---|---|---|---|---|---|---|---|---|\n");

    const dim3 blocks[2] = { dim3(16, 16), dim3(32, 8) };
    int all_ok = 1;

    for (int i = 0; i < count; ++i) {
        Image in = {0, 0, NULL};
        if (!load_ppm(paths[i], &in)) {
            fprintf(stderr, "Cannot load %s\n", paths[i]);
            fclose(csv);
            return 0;
        }
        int sw = in.width, sh = in.height;
        int dw = sw * SCALE_NUM / SCALE_DEN, dh = sh * SCALE_NUM / SCALE_DEN;
        if (dw < 1) dw = 1;
        if (dh < 1) dh = 1;

        RowResult rows[3];
        // 1. correctness first, outside timing
        for (int b = 0; b < 2; ++b)
            rows[b + 1].verified = verify_pipeline(&in, dw, dh, blocks[b], 0);
        free_image(&in);

        // 2-3. timing
        if (!time_cpu(paths[i], dw, dh, &rows[0])) { fclose(csv); return 0; }
        for (int b = 0; b < 2; ++b)
            if (!time_gpu(paths[i], dw, dh, blocks[b], &rows[b + 1])) { fclose(csv); return 0; }

        // 4. metrics
        double in_mp = (double)sw * sh / 1e6, out_mp = (double)dw * dh / 1e6;
        for (int r = 0; r < 3; ++r) {
            RowResult *x = &rows[r];
            double speedup = rows[0].median_s / x->median_s;
            double ops = 1.0 / x->median_s;
            int gpu = (r > 0);
            all_ok &= x->verified;

            printf("| %dx%d | %dx%d | %s | %s | %.4f | %.2f | %.2f | %.2f | %.2f | ",
                   sw, sh, dw, dh, x->label, x->grid, x->median_s, speedup, ops,
                   in_mp * ops, out_mp * ops);
            if (gpu) printf("%.3f | %.3f | %s |\n", x->kernel_ms, x->device_ms,
                            x->verified ? "PASS" : "FAIL");
            else     printf("- | - | reference |\n");

            fprintf(csv, "%s,%d,%d,%d,%d,%s,%.6f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%s,%s,%.6f,%.6f,%s\n",
                    paths[i], sw, sh, dw, dh, x->label, x->median_s, speedup, ops,
                    in_mp * ops, out_mp * ops,
                    gpu ? x->kernel_ms : 0.0, gpu ? x->device_ms : 0.0,
                    gpu ? x->label + 4 : "-", x->grid, x->min_s, x->max_s,
                    gpu ? (x->verified ? "PASS" : "FAIL") : "reference");
        }
    }
    fclose(csv);

    printf("\nResults written to %s\n", csv_path);
    if (!all_ok)
        printf("WARNING: at least one GPU configuration FAILED verification. "
               "Run 'app verify' and fix it before using these numbers.\n");
    return all_ok;
}
