#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p build
swiftc \
  Sources/Theme.swift \
  Sources/CanvasView.swift \
  Sources/OutputSettings.swift \
  Sources/ScrollingCapture.swift \
  Tests/AnnotationIntegrityTests.swift \
  -framework Cocoa \
  -framework CoreImage \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -o build/annotation-integrity-tests

build/annotation-integrity-tests
