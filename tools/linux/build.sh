#!/bin/bash
# Builds libGMNFC.so on a Linux machine. To run on Ubuntu 22.04 too, build there or in a 22.04 chroot (RUN=<command prefix>).
cd "$(dirname "$0")/../../source/GMNFC_gml/extensions/GMNFC/source" || exit 1
mkdir -p out
$RUN cmake --preset linux-clang-x64-release > out/build.log 2>&1 && $RUN cmake --build --preset linux-clang-x64-release >> out/build.log 2>&1; echo "build exit $?"
grep -E "warning|error" out/build.log | sort | uniq -c | head -30
ldd ../*.so; objdump -T ../*.so | grep -oE "(GLIBC|GLIBCXX|CXXABI)_[0-9.]+" | sort -Vu | tail -3; objdump -T ../*.so | grep -c "__EXT_NATIVE__"
strings ../*.so | grep -E "/home/" && echo "USER PATH IN THE LIBRARY" || echo "no user paths"
