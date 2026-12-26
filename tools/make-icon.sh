#!/bin/bash
# Copyright © 2026 Kron Kastrati
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
swift tools/make-icon.swift Resources/AppIcon.icon/Assets
tmp="$(mktemp -d)"
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$tmp" --app-icon AppIcon --platform macosx \
    --minimum-deployment-target 14.0 --output-partial-info-plist "$tmp/partial.plist" > /dev/null
cp "$tmp/AppIcon.icns" "$tmp/Assets.car" Resources/
