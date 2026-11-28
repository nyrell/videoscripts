#!/bin/bash
#
# Loop over all image files and upscale them with Real-ESRGAN.

# Configuration
# ----------------------------------------------------------------------

# The output directory
OUTPUT_DIR="script_output"

# Real-ESRGAN ncnn-vulkan (release v0.2.5.0, Ubuntu zip). Not packaged;
# override the install folder with REALESRGAN_DIR.
REALESRGAN_DIR="${REALESRGAN_DIR:-$HOME/opt/realesrgan}"
REALESRGAN="${REALESRGAN_DIR}/realesrgan-ncnn-vulkan"
MODEL_DIR="${REALESRGAN_DIR}/models"

MODEL="realesr-animevideov3-x3"
SCALE=3

# Fixed tile size. With the default (0 = auto) the tile size depends on the
# VRAM free at that moment, and the pixels at the tile seams then differ from
# run to run. A fixed size gives byte-identical output.
TILE_SIZE=200

KEEP_SIZE=0



# Handle arguments
# ----------------------------------------------------------------------
SCRIPT_NAME=$(basename "${BASH_SOURCE[0]}")

usage() {
    echo "Loop over all files in a directory, and upscale image files (png, jpg, webp) 3x"
    echo "with Real-ESRGAN, model ${MODEL}. Output goes to \"${OUTPUT_DIR}/\"."
    echo
    echo "Usage:"
    echo "   ${SCRIPT_NAME} [--keep-size]"
    echo
    echo "   --keep-size   After the upscale, resize the result back to the original's pixel size"
    echo
    exit 1
}

OPTIONS=$(getopt -o 'h' --long 'help,keep-size' -n "$SCRIPT_NAME" -- "$@")
if [ $? != 0 ]; then
    echo "Failed parsing options" >&2
    exit 1
fi

eval set -- "$OPTIONS"
while true; do
    case "$1" in
        '--keep-size')
            KEEP_SIZE=1
            shift
            ;;
        '-h'|'--help') usage;;
        '--') shift; break;;
        *) break;;
    esac
done

if [ ! -x "${REALESRGAN}" ]; then
    echo "Real-ESRGAN not found: ${REALESRGAN} (set REALESRGAN_DIR)" >&2
    exit 1
fi

if [ ${KEEP_SIZE} == 1 ]; then
    echo "Upscale ${SCALE}x with ${MODEL}, then resize back to the original size"
else
    echo "Upscale ${SCALE}x with ${MODEL}"
fi



# Start
# ----------------------------------------------------------------------
print_header()
{
  STR=$1        # The string to print as a header
  UNDERLINE=$2  # The character to use as underline, for example "-"

  COUNT=${#STR}
  echo
  echo $STR
  eval printf "%.s${UNDERLINE}" {1.."$COUNT"}
  echo
}

mkdir -p ${OUTPUT_DIR}

TMP_DIR=$(mktemp -d)
trap 'rm -rf "${TMP_DIR}"' EXIT

for F in *.png *.PNG *.jpg *.JPG *.jpeg *.JPEG *.webp *.WEBP ; do
    if [ -f "$F" ]; then
        print_header "Processing \"$F\"" "-"

        OUT="${OUTPUT_DIR}/${F}"
        ESRGAN_ARGS="-m \"${MODEL_DIR}\" -n ${MODEL} -s ${SCALE} -t ${TILE_SIZE}"

        if [ ${KEEP_SIZE} == 1 ]; then
            SIZE=$(identify -format '%wx%h' "${F}[0]")
            echo "Original size: ${SIZE}"
            echo
            # Upscale to a lossless temp file, so a jpg is only encoded once
            TMP="${TMP_DIR}/upscaled.png"
            bash -xc "\"${REALESRGAN}\" -i \"$F\" -o \"${TMP}\" ${ESRGAN_ARGS}" || { echo "FAILED: $F" >&2; continue; }
            bash -xc "convert \"${TMP}\" -resize \"${SIZE}!\" \"${OUT}\""
        else
            echo
            bash -xc "\"${REALESRGAN}\" -i \"$F\" -o \"${OUT}\" ${ESRGAN_ARGS}" || echo "FAILED: $F" >&2
        fi
        echo
    fi
done

echo "Done!"
