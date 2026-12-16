#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
xcodebuild -project NextUp.xcodeproj -scheme NextUp -configuration Release -derivedDataPath build/DerivedData build "$@"
rm -rf build/NextUp.app
ditto build/DerivedData/Build/Products/Release/NextUp.app build/NextUp.app
echo "Built $(pwd)/build/NextUp.app"
