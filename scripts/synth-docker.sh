#!/usr/bin/env bash
# Copyright 2026 ETH Zurich and University of Bologna.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# Run the RedMulE Yosys synthesis (IHP SG13G2, 130nm) inside the
# iic-osic-tools container, which ships yosys (+slang frontend), bender
# and the IHP Open PDK. Inspired by the croc flow.
#
# Usage:
#   ./scripts/synth-docker.sh                      # flist + synthesis
#   ./scripts/synth-docker.sh TOP_DESIGN=redmule_top
#   IMAGE=my/image:tag ./scripts/synth-docker.sh   # custom image
set -euo pipefail

IMAGE=${IMAGE:-hpretl/iic-osic-tools:2026.12}
REPO=$(cd "$(dirname "$0")/.." && pwd)

# only forward variables that are actually set (an empty TOP_DESIGN/SYNTH_PARAMS
# env var would otherwise shadow the make/tcl defaults)
DOCKER_ENV_ARGS=()
[ -n "${SYNTH_PARAMS:-}" ]  && DOCKER_ENV_ARGS+=(-e "SYNTH_PARAMS=$SYNTH_PARAMS")
[ -n "${TOP_PERIOD_PS:-}" ] && DOCKER_ENV_ARGS+=(-e "TOP_PERIOD_PS=$TOP_PERIOD_PS")
[ -n "${TOP_DESIGN:-}" ]    && DOCKER_ENV_ARGS+=(-e "TOP_DESIGN=$TOP_DESIGN")

docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "$REPO":/fosic/designs/redmule \
    -w /fosic/designs/redmule \
    "${DOCKER_ENV_ARGS[@]}" \
    --entrypoint /bin/bash \
    "$IMAGE" -c \
    "export PATH=/foss/tools/bin:\$PATH && make yosys-flist yosys Bender=bender YOSYS=yosys $*"