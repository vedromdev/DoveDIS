#!/bin/bash
# Builds and runs the pure Swift DIS algorithm test suite.
# Run from the project root: ./Tests/run_tests.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

mkdir -p /tmp/pingpulse-dis-tests
xcrun swiftc -O -swift-version 5 \
  -target arm64-apple-macosx14.0 \
  -sdk "$(xcrun --show-sdk-path)" \
  -o /tmp/pingpulse-dis-tests/distests \
  PingPulseSource/DISCore.swift Tests/main.swift

/tmp/pingpulse-dis-tests/distests
