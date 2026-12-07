#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
"${FLUTTER_BIN:-flutter}" build macos "$@"
