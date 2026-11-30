
import argparse
import sys


def read_token(file):
    """Read a PPM header token, skipping comments."""
    token = bytearray()

    while True:
        char = file.read(1)

        if not char:
            raise ValueError("Unexpected end of PPM header")

        if char == b"#":
            file.readline()
        elif not char.isspace():
            token.extend(char)
            break

    while True:
        char = file.read(1)

        if not char or char.isspace():
            break

        token.extend(char)

    return bytes(token)


def load_ppm(filename):
    """Load an 8-bit binary P6 RGB image."""
    with open(filename, "rb") as file:
        magic = read_token(file)

        if magic != b"P6":
            raise ValueError(f"{filename}: Expected P6 PPM format")

        width = int(read_token(file))
        height = int(read_token(file))
        max_value = int(read_token(file))

        if width <= 0 or height <= 0:
            raise ValueError("Invalid image dimensions")

        if max_value != 255:
            raise ValueError("Expected maximum RGB value of 255")

        pixels = file.read()

        expected_size = width * height * 3

        if len(pixels) != expected_size:
            raise ValueError(
                f"{filename}: Invalid pixel data size"
            )

        return width, height, pixels


def compare_images(reference_file, output_file):
    """Compare every RGB channel of every pixel."""

    ref_width, ref_height, ref_pixels = load_ppm(reference_file)
    out_width, out_height, out_pixels = load_ppm(output_file)

    print("=" * 55)
    print("PIXEL-BY-PIXEL IMAGE COMPARISON")
    print("=" * 55)

    print(f"Reference image: {reference_file}")
    print(f"Output image:    {output_file}")

    print(f"Reference size:  {ref_width} x {ref_height}")
    print(f"Output size:     {out_width} x {out_height}")

    if (ref_width, ref_height) != (out_width, out_height):
        print("\nFAIL: Image dimensions do not match.")
        return False

    total_pixels = ref_width * ref_height

    mismatched_pixels = 0
    mismatched_channels = 0
    max_difference = 0
    total_difference = 0
    examples = []

    for i in range(0, len(ref_pixels), 3):

        ref_rgb = ref_pixels[i:i + 3]
        out_rgb = out_pixels[i:i + 3]

        if ref_rgb != out_rgb:
            mismatched_pixels += 1

            if len(examples) < 5:
                pixel_index = i // 3
                x = pixel_index % ref_width
                y = pixel_index // ref_width

                examples.append(
                    (x, y, tuple(ref_rgb), tuple(out_rgb))
                )

        for ref_value, out_value in zip(ref_rgb, out_rgb):

            difference = abs(ref_value - out_value)

            if difference != 0:
                mismatched_channels += 1

            max_difference = max(max_difference, difference)
            total_difference += difference

    matching_pixels = total_pixels - mismatched_pixels

    accuracy = 100.0 * matching_pixels / total_pixels

    mean_difference = total_difference / (total_pixels * 3)

    print("-" * 55)
    print(f"Total pixels:          {total_pixels:,}")
    print(f"Matching pixels:       {matching_pixels:,}")
    print(f"Mismatched pixels:     {mismatched_pixels:,}")
    print(f"Mismatched channels:   {mismatched_channels:,}")
    print(f"Pixel agreement:       {accuracy:.6f}%")
    print(f"Maximum difference:    {max_difference}")
    print(f"Mean absolute error:   {mean_difference:.6f}")

    if examples:
        print("\nFirst mismatched pixels:")

        for x, y, ref_rgb, out_rgb in examples:
            print(
                f"  ({x}, {y}): "
                f"Expected {ref_rgb}, Got {out_rgb}"
            )

    print("-" * 55)

    if mismatched_pixels == 0:
        print("PASS: Images are pixel-by-pixel identical.")
        return True

    print("FAIL: Pixel differences detected.")
    return False


def main():
    parser = argparse.ArgumentParser(
        description="Compare two P6 PPM images pixel by pixel."
    )

    parser.add_argument(
        "reference",
        help="Expected or CPU reference image"
    )

    parser.add_argument(
        "output",
        help="Image to verify"
    )

    args = parser.parse_args()

    try:
        passed = compare_images(args.reference, args.output)
        return 0 if passed else 1

    except (OSError, ValueError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
