#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
archive=build/sparkle.tar.xz
if [[ ! -f "$archive" ]]; then
    curl --retry 3 -fsSL https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz -o "$archive.part"
    mv "$archive.part" "$archive"
fi
echo "34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e  $archive" | shasum -a 256 -c -
mkdir -p build/sparkle
tar -xJf "$archive" -C build/sparkle
