#!/usr/bin/env bash
# Copyright 2026 ETH Zurich and University of Bologna.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# Build a yosys-slang plugin (with an up-to-date embedded slang) inside the
# iic-osic-tools container and install it as synth/tools/slang.so.
#
# Why: the yosys-slang plugin shipped with iic-osic-tools:2025.07.pre1
# embeds slang rev 1899fc5a (2025-06-18), which fails to elaborate
# hierarchical references into interface instances (used pervasively by
# hwpe-stream/hci). Rev 037f53b of yosys-slang (2025-07-14) embeds slang
# a7cb4c6 which fixes this and is still API-compatible with yosys 0.54.
#
# Usage: ./scripts/build-slang-plugin.sh [yosys-slang-commit]
set -euo pipefail

IMAGE=${IMAGE:-hpretl/iic-osic-tools:2025.07.pre1}
REPO=$(cd "$(dirname "$0")/.." && pwd)
COMMIT=${1:-037f53b}

docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "$REPO":/fosic/designs/redmule \
    -w /fosic/designs/redmule/synth/tools-build/yosys-slang \
    --entrypoint /bin/bash \
    "$IMAGE" -c "
        set -e
        export PATH=/foss/tools/bin:\$PATH
        if [ ! -f third_party/slang/CMakeLists.txt ]; then
            git checkout -q $COMMIT
            git submodule update --init --depth 1 third_party/slang third_party/fmt
        fi
        make -j\$(nproc) YOSYS_PREFIX=/foss/tools/bin/
        cp build/slang.so ../tools/slang.so
    "

echo "installed $REPO/synth/tools/slang.so"