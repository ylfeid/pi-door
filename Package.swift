// swift-tools-version:5.10
// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import PackageDescription

let package = Package(
    name: "PiDoor",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PiDoor",
            path: "Sources/PiDoor"
        )
    ]
)
