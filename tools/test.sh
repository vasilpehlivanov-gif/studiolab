#!/bin/bash
# Builds the audio core and runs every audio test. Works on macOS and Linux.
set -e
cd "$(dirname "$0")/.."; O=${TMPDIR:-/tmp}/slt; mkdir -p "$O"; CXX=${CXX:-c++}
for f in StudioLab/Engine/*.cpp Tests/test.cpp; do o="$O/$(basename "$f" .cpp).o"; if [ ! "$o" -nt "$f" ] || [ -n "$(find StudioLab/Engine -name '*.h*' -newer "$o")" ]; then $CXX -std=c++17 -O2 -Wall -Wno-misleading-indentation -Wno-unused-variable -Wno-nullability-completeness -c "$f" -o "$o" & fi; done; wait
$CXX "$O"/*.o -o "$O/run" -lpthread && "$O/run"
