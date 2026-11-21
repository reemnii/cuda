# CUDA brightness and nearest-neighbor resize

## Brightness

The CUDA brightness kernel assigns one thread to each pixel of a packed RGB image. Each thread adds the brightness offset to all three channels and clamps the results to 0–255. A two-dimensional grid covers the image, with bounds checks preventing threads in partially filled blocks from accessing pixels outside it.

## Nearest-neighbor resize

The resize kernel assigns one thread to each output pixel. It maps each output pixel center to the input using `sx = (x + 0.5) * source_width / output_width - 0.5`, and the equivalent expression for `sy`. The coordinates are rounded to the nearest integer, with halfway cases away from zero, and clamped to the input edges. The thread copies the selected input pixel's three RGB channels. This follows the mapping in `cpu_resize` in `cpu.c`. Bounds checks prevent writes outside the output image.

## Testing and timing

The benchmark checks every output byte against scalar formulas matching `cpu.c`, for both 16×16 and 32×8 thread blocks. It exercises positive and negative brightness offsets, upscaling, downscaling, and image dimensions that do not divide evenly by either block shape. The timed cases are also checked: brightness uses a deterministic 1920×1080 RGB image with offset +10; resize maps the same dimensions to 1280×720.

For each timed case, 10 warm-up launches are followed by 100 individually measured launches. CUDA events bracket each kernel and the benchmark reports the median in milliseconds. The event interval excludes allocations, data transfers, correctness checks and file I/O. Consequently these measurements cannot be directly compared with CPU timings that include those activities.

## Results and Plot 1

Results are pending execution: the NVIDIA GeForce MX570 A is visible on this machine, but the CUDA compiler `nvcc` was not found. The actual timings and faster configuration cannot be determined until the benchmark is compiled and run. After a successful run, `cuda_timings.csv` contains the measurements and the plotting script generates `plot1_cuda_blocks.png`. Add the measured values, GPU and CUDA toolkit version to the final report.

## Running the benchmark

Install the CUDA toolkit and a compatible host C++ compiler, then use a CUDA-enabled developer command prompt:

```text
nvcc -O2 --fmad=false cuda_brightness.cu cuda_resize.cu -o cuda_benchmark
cuda_benchmark
python plot_cuda.py
```

Python and Matplotlib are required for the plot. Check that all benchmark cases report PASS before using the results. The `--fmad=false` option matches the reference's documented floating-point contraction setting.
