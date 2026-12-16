#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build docs
xcrun swiftc -swift-version 6 -parse-as-library -D SCREENSHOT NextUp/*.swift NextUp/{Google,Views,Support}/*.swift scripts/Screenshot.swift -o build/render-screenshot
build/render-screenshot
