// verify.cu - automated pixel-by-pixel correctness verification
// Owner: Asmaa
//
// Every byte of every stage (resize, brightness, blur) produced by the GPU is
// compared with Reem's CPU reference. A stage passes only if ALL bytes match
// exactly (borders included). Verification is never inside a timed interval.

#include "app.h"

VerifyResult compare_buffers(const unsigned char *cpu, const unsigned char *gpu,
                             int width, int height) {
    VerifyResult r = {0, -1, -1, -1, 0, 0, 0};
    size_t n = (size_t)width * height * 3;
    for (size_t i = 0; i < n; ++i) {
        int d = abs((int)cpu[i] - (int)gpu[i]);
        if (d == 0) continue;
        if (r.mismatches == 0) {
            size_t pixel = i / 3;
            r.first_x = (int)(pixel % width);
            r.first_y = (int)(pixel / width);
            r.first_c = (int)(i % 3);
            r.cpu_val = cpu[i];
            r.gpu_val = gpu[i];
        }
        if (d > r.max_diff) r.max_diff = d;
        r.mismatches++;
    }
    return r;
}

static int report_stage(const char *stage, VerifyResult r, int w, int h, int verbose) {
    long long total = (long long)w * h * 3;
    if (r.mismatches == 0) {
        if (verbose) printf("    %-10s PASS (%lld bytes)\n", stage, total);
        return 1;
    }
    static const char *ch = "RGB";
    printf("    %-10s FAIL: %lld of %lld bytes differ, max diff %d; first at "
           "(x=%d, y=%d, %c): CPU %d vs GPU %d\n",
           stage, r.mismatches, total, r.max_diff,
           r.first_x, r.first_y, ch[r.first_c], r.cpu_val, r.gpu_val);
    return 0;
}

int verify_pipeline(const Image *input, int dw, int dh, dim3 block, int verbose) {
    size_t bytes = (size_t)dw * dh * 3;
    unsigned char *c_res = (unsigned char *)malloc(bytes), *g_res = (unsigned char *)malloc(bytes);
    unsigned char *c_bri = (unsigned char *)malloc(bytes), *g_bri = (unsigned char *)malloc(bytes);
    unsigned char *c_out = (unsigned char *)malloc(bytes), *g_out = (unsigned char *)malloc(bytes);
    if (!c_res || !g_res || !c_bri || !g_bri || !c_out || !g_out) {
        fprintf(stderr, "verify: out of memory\n");
        exit(1);
    }

    cpu_process(input->data, input->width, input->height, c_out, dw, dh, c_res, c_bri);
    gpu_process(input->data, input->width, input->height, g_out, dw, dh, block,
                NULL, g_res, g_bri);

    if (verbose)
        printf("  %dx%d -> %dx%d, block %ux%u\n",
               input->width, input->height, dw, dh, block.x, block.y);

    // Stages are checked in pipeline order. If an early stage fails, later
    // stages will also differ; fix the first failing stage first.
    int ok = 1;
    ok &= report_stage("resize",     compare_buffers(c_res, g_res, dw, dh), dw, dh, verbose);
    ok &= report_stage("brightness", compare_buffers(c_bri, g_bri, dw, dh), dw, dh, verbose);
    ok &= report_stage("blur",       compare_buffers(c_out, g_out, dw, dh), dw, dh, verbose);

    free(c_res); free(g_res); free(c_bri); free(g_bri); free(c_out); free(g_out);
    return ok;
}

// Deterministic pattern with gradients, a checkerboard and pseudo-random
// noise, so resize, brightness clipping and blur borders are all exercised.
int make_test_image(Image *image, int width, int height, unsigned seed) {
    image->width = width;
    image->height = height;
    image->data = (unsigned char *)malloc((size_t)width * height * 3);
    if (!image->data) return 0;
    unsigned state = seed ? seed : 1u;
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            state = state * 1664525u + 1013904223u;          // LCG noise
            unsigned char *p = image->data + ((size_t)y * width + x) * 3;
            int checker = ((x / 8) + (y / 8)) & 1;
            p[0] = (unsigned char)((x * 255) / (width > 1 ? width - 1 : 1));
            p[1] = (unsigned char)((y * 255) / (height > 1 ? height - 1 : 1));
            p[2] = checker ? (unsigned char)(250 + (state >> 29)) : (unsigned char)(state >> 24);
        }
    }
    return 1;
}

int verify_selftest(void) {
    // {src_w, src_h, dst_w, dst_h}: up- and down-scaling, odd sizes that do
    // not divide by 16x16 or 32x8, tiny images where every pixel is a border.
    static const int cases[][4] = {
        {  64,   48,   64,   48},   // same size
        { 640,  480,  320,  240},   // exact 2x reduction
        { 640,  480, 1280,  960},   // exact 2x enlargement
        { 333,  217,  250,  163},   // odd sizes, reduction
        {  37,   23,  101,   59},   // odd sizes, enlargement
        {   3,    3,    3,    3},   // every pixel is a border pixel
        {   1,    1,    5,    7},   // single source pixel
        {1920, 1080, 1280,  720},   // Shahd's timed case
    };
    const dim3 blocks[] = { dim3(16, 16), dim3(32, 8) };
    int n = (int)(sizeof(cases) / sizeof(cases[0]));
    int passed = 0, total = 0;

    printf("Verification self-test (brightness offset %+d)\n", BRIGHTNESS);
    for (int i = 0; i < n; ++i) {
        Image img = {0, 0, NULL};
        if (!make_test_image(&img, cases[i][0], cases[i][1], 1234u + i)) return 0;
        for (int b = 0; b < 2; ++b) {
            ++total;
            passed += verify_pipeline(&img, cases[i][2], cases[i][3], blocks[b], 1);
        }
        free_image(&img);
    }
    printf("%d / %d configurations passed: %s\n", passed, total,
           passed == total ? "ALL PASS" : "FAILED");
    return passed == total;
}
