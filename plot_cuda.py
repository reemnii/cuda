"""Plot benchmark results. Usage: python plot_cuda.py [cuda_timings.csv]."""
import csv
import sys
import matplotlib.pyplot as plt

path = sys.argv[1] if len(sys.argv) > 1 else "cuda_timings.csv"
with open(path, newline="", encoding="utf-8") as file:
    rows = list(csv.DictReader(file))

configs = ["16x16", "32x8"]
fig, axes = plt.subplots(1, 2, figsize=(9, 4), constrained_layout=True)
for ax, operation in zip(axes, ("brightness", "resize")):
    selected = [row for row in rows if row["operation"] == operation]
    if len(selected) != 2 or {row["block"] for row in selected} != set(configs):
        raise ValueError(f"Expected one result per configuration for {operation}")
    by_block = {row["block"]: row for row in selected}
    values = [float(by_block[block]["median_ms"]) for block in configs]
    ax.bar(configs, values, color=["#326c9c", "#e38b38"])
    ax.set(title=operation.capitalize(), xlabel="Block configuration (threads)",
           ylabel="Median kernel time (ms)")
    for i, value in enumerate(values):
        ax.annotate(f"{value:.4f}", (i, value), ha="center", va="bottom")
fig.suptitle("Plot 1: Execution time vs. block configuration")
fig.savefig("plot1_cuda_blocks.png", dpi=200)
print("Saved plot1_cuda_blocks.png")
