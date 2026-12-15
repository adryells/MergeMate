#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
archive=build/MergeMate-0.6.0-source.zip
COPYFILE_DISABLE=1 zip -q -X -FS -r "$archive" Package.swift Sources Tests scripts docs .github .gitignore LICENSE README.md README.pt-BR.md CONTRIBUTING.md CHANGELOG.md SECURITY.md build.sh test.sh -x '*/.DS_Store'
unzip -tq "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
