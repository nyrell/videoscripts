#!/bin/bash
#
# Loop over all relevant (video) files and re-encode them to mp4 with a
# fixed keyframe interval, keeping resolution/frame rate/quality as close
# to the original as possible.
#
# The point is smooth scrubbing: a keyframe every N seconds means the
# player can jump to any point in the timeline without decoding a long
# run of frames first (which is what makes seeking feel "jumpy" in old
# downloaded videos with keyframes every 10 seconds or more).

# Configuration
# ----------------------------------------------------------------------

# The output directory
OUTPUT_DIR="script_output_seekable"

# Keyframe interval in seconds. Lower = finer timeline scrubbing, larger files.
# A keyframe every 1 second means players can seek at 1-second granularity.
# Fractions are allowed, for example 0.5
KEYFRAME_INTERVAL_SEC=1

# Quality of the re-encoded video
# CRF, Constant Rate Factor: 0-51 (Best - Worst), Default: 23
#   17 should be "visually lossless"
# Since the input here is normally already compressed, a low value is used to
# avoid adding a second generation of visible compression artifacts.
QUALITY=16

# x264 preset. Slower = better quality per bit, but takes longer to encode.
PRESET="slow"

AUDIO_DEFAULT="-c:a aac -b:a 192k"



# Handle arguments
# ----------------------------------------------------------------------
SCRIPT_NAME=$(basename "${BASH_SOURCE[0]}")

usage() {
    echo "Loop over all video files in a directory and re-encode them to mp4 (x264) with a fixed"
    echo "keyframe interval, so that seeking in the timeline becomes smooth. Resolution, frame"
    echo "rate and aspect ratio are kept as-is, and the quality setting is chosen so that the"
    echo "re-encode should be visually lossless."
    echo
    echo "Usage:"
    echo "   ${SCRIPT_NAME} [--keyframes SEC] [--all-keyframes] [--crf N] [--preset NAME]"
    echo
    echo "   --keyframes SEC   Seconds between keyframes. Default: ${KEYFRAME_INTERVAL_SEC}"
    echo "                     Fractions are allowed, for example 0.5"
    echo "   --all-keyframes   Make every frame a keyframe (frame exact seeking, big files)."
    echo "   --crf N           Constant Rate Factor 0-51, lower is better. Default: ${QUALITY}"
    echo "                     0 is truly lossless, 16-18 is visually lossless."
    echo "   --preset NAME     x264 preset (ultrafast ... veryslow). Default: ${PRESET}"
    echo
    exit 1
}

OPTIONS=$(getopt -o 'hk:q:' --long 'help,keyframes:,all-keyframes,crf:,preset:' -n "$SCRIPT_NAME" -- "$@")
if [ $? != 0 ]; then
    echo "Failed parsing options" >&2
    exit 1
fi

eval set -- "$OPTIONS"
while true; do
    case "$1" in
        '-k'|'--keyframes')    KEYFRAME_INTERVAL_SEC="$2"; shift 2;;
        '--all-keyframes')     KEYFRAME_INTERVAL_SEC=0; shift;;
        '-q'|'--crf')          QUALITY="$2"; shift 2;;
        '--preset')            PRESET="$2"; shift 2;;
        '-h'|'--help')         usage;;
        '--')                  shift; break;;
        *)                     break;;
    esac
done

if [[ "${KEYFRAME_INTERVAL_SEC}" == "0" ]]; then
    echo "Keyframe interval: every frame is a keyframe"
else
    echo "Keyframe interval: ${KEYFRAME_INTERVAL_SEC} s"
fi
echo "Quality: CRF ${QUALITY}, preset ${PRESET}"



# Start
# ----------------------------------------------------------------------
print_header()
{
  STR=$1        # The string to print as a header
  UNDERLINE=$2  # The character to use as underline, for example "-"

  COUNT=${#STR}
  echo
  echo "$STR"
  eval printf "%.s${UNDERLINE}" {1.."$COUNT"}
  echo
}

mkdir -p ${OUTPUT_DIR}

for F in *.avi *.AVI *.mpeg *.MPEG *.mpg *.MPG *.mod *.MOD *.mov *.MOV *.flv *.FLV *.mts *.MTS *.mkv *.MKV *.webm *.WEBM *.wmv *.WMV *.3gp *.3GP *.mp4 *.MP4; do
    if [ -f "$F" ]; then
        print_header "Processing \"$F\"" "-"
        mediainfo --Inform="Video;Resolution=%Width%x%Height%, Rotation: %Rotation% deg, Frame rate=%FrameRate% FPS (%FrameRate_Mode/String%), Format=%Format%" "${F}"

        # -force_key_frames places the keyframes on the timeline rather than on a
        # frame count, so it works for fractional intervals and for variable frame
        # rates too. Note that -g must NOT be combined with it, that only results
        # in extra keyframes just beside the wanted ones.
        if [[ "${KEYFRAME_INTERVAL_SEC}" == "0" ]]; then
            KEYFRAMES="-g 1 -keyint_min 1"
        else
            KEYFRAMES="-force_key_frames \"expr:gte(t,n_forced*${KEYFRAME_INTERVAL_SEC})\""
        fi

        # Only convert the pixel format when the source is not already 4:2:0,
        # otherwise the video is passed through untouched (no scaling, no
        # filters, original frame rate).
        MORE_PARAMS=""
        CHROMA_SUB_SAMPLING=$(mediainfo --Inform="Video;%ChromaSubsampling%" "${F}")
        if [[ -n "${CHROMA_SUB_SAMPLING}" && "${CHROMA_SUB_SAMPLING}" != *"4:2:0"* ]]; then
            echo "NOTE: ChromaSubsampling=${CHROMA_SUB_SAMPLING}, adding pixel format conversion flag!"
            MORE_PARAMS="-pix_fmt yuv420p"
        fi

        SCAN_TYPE=$(mediainfo --Inform="Video;%ScanType%" "${F}")
        if [[ "${SCAN_TYPE}" == "Interlaced" ]]; then
            echo "WARNING: This video is interlaced. It is re-encoded as-is, use video_make_mp4.sh if you want it deinterlaced."
        fi

        # Audio is copied when it already is AAC, so that it is not re-compressed
        AUDIO="-c:a copy"
        AUDIO_CODEC=$(mediainfo --Inform="Audio;%Format/String%" "${F}")
        if [[ -z "${AUDIO_CODEC}" ]]; then
            echo "NOTE: No audio track found."
            AUDIO="-an"
        elif [[ "${AUDIO_CODEC}" == *"AAC"* ]]; then
            echo "NOTE: Detected audio codec \"${AUDIO_CODEC}\". No conversion needed!"
        else
            echo "NOTE: Detected audio codec \"${AUDIO_CODEC}\". Converting to AAC."
            AUDIO=${AUDIO_DEFAULT}
        fi

        echo
        bash -xc "ffmpeg -loglevel warning -i \"$F\" -vcodec libx264 -preset ${PRESET} -crf ${QUALITY} ${KEYFRAMES} ${MORE_PARAMS} ${AUDIO} -movflags +faststart \"${OUTPUT_DIR}/${F%.*}.mp4\" -y"
        echo
    fi
done

echo "Done!"
