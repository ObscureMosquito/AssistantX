#!/bin/sh
# make-model.sh MODEL.nemo LANGUAGE CALIBRATION.tsv OUT.axm

set -eu
[ $# -eq 4 ] || { sed -n '2p' "$0" | sed 's/^# //'; exit 2; }
py=${PYTHON:-python3}
nemo=$1; language=$2; calibration=$3; out=$4
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
asr="$here/../../AssistantdX/ASR"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

"$py" "$here/convert.py" "$nemo" "$work/q8.axm"

xcrun --sdk macosx clang -O2 -DAX_CALIB -I"$asr" -o "$work/axcalib" "$here/axcalib.c" \
    "$asr/axm.c" "$asr/engine.c" "$asr/ops.c" "$asr/vad.c" "$asr/pieces.c" \
    "$asr/kernels/a7k3x3.S" "$asr/kernels/a7_ops.S" -framework Accelerate
jobs=4
stats=""
pids=""
i=0
while [ $i -lt $jobs ]; do
    mkdir "$work/stats$i"
    "$work/axcalib" "$work/q8.axm" "$work/stats$i" -m "$calibration" -part $i $jobs &
    pids="$pids $!"
    stats="$stats${stats:+,}$work/stats$i"
    i=$((i + 1))
done
for pid in $pids; do
    wait "$pid"
done

"$py" "$here/quantize.py" "$work/q8.axm" "$stats" "$out" "$language"
