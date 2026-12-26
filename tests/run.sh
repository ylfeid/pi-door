#!/bin/bash
# Copyright © 2026 Kron Kastrati
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=tests/out
BUNDLE=$OUT/Harness.app/Contents
mkdir -p $OUT/src $BUNDLE/MacOS $BUNDLE/Resources
cp tests/harness.swift $OUT/src/main.swift
cp Resources/pihole-logo.svg $BUNDLE/Resources/
python3 -I tests/mock_pihole.py 8053 > $OUT/mock-8053.log 2>&1 & M1=$!
python3 -I tests/mock_pihole.py 8054 --open > $OUT/mock-8054.log 2>&1 & M2=$!
trap 'kill $M1 $M2 2>/dev/null' EXIT
swiftc -O $(ls Sources/PiDoor/*.swift | grep -v main.swift) $OUT/src/main.swift -o $BUNDLE/MacOS/harness
for port in 8053 8054; do
    for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$port/" && break; sleep 0.1; done
done
$BUNDLE/MacOS/harness "$PWD/$OUT"
