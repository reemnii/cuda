#!/bin/sh
# Build the main program (Linux / lab machine with the CUDA toolkit).
# Shahd's cuda_brightness.cu contains its own benchmark main(), so it is
# compiled separately with main renamed, so it does not clash with main.cu.
# When Sara's cuda_blur.cu is in the repo, replace cuda_blur_stub.cu with cuda_blur.cu below.
set -e
nvcc -O2 --fmad=false -Xcompiler -ffp-contract=off -Dmain=shahd_benchmark_main -c cuda_brightness.cu -o cuda_brightness_lib.o
nvcc -O2 --fmad=false -Xcompiler -ffp-contract=off -o app main.cu verify.cu benchmark.cu cuda_resize.cu cuda_blur_stub.cu \
     cpu.c image_io.c cuda_brightness_lib.o -lm
echo "Built ./app"
