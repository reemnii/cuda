@echo off
REM Build the main program (Windows, run from an "x64 Native Tools" / CUDA developer prompt).
REM Shahd's cuda_brightness.cu contains its own benchmark main(), so it is
REM compiled separately with main renamed, so it does not clash with main.cu.
REM When Sara's cuda_blur.cu is in the repo, replace cuda_blur_stub.cu with cuda_blur.cu below.

nvcc -O2 --fmad=false -Xcompiler /fp:precise -Dmain=shahd_benchmark_main -c cuda_brightness.cu -o cuda_brightness_lib.obj || exit /b 1
nvcc -O2 --fmad=false -Xcompiler /fp:precise -o app.exe main.cu verify.cu benchmark.cu cuda_resize.cu cuda_blur_stub.cu cpu.c image_io.c cuda_brightness_lib.obj || exit /b 1
echo Built app.exe
