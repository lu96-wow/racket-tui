#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# English tutorial for the Racket documentation site.
raco scribble --htmls --dest cursor/build cursor/index.scrbl

# Chinese tutorial source (GitHub version is cursor/README.md).
raco scribble --htmls --dest cursor/build-zh cursor/index.zh.scrbl
