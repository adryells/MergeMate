#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
slug=${1:?Pass the release OWNER/REPO}
[[ "$slug" =~ ^[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+$ ]] || exit 2
arm=$(shasum -a 256 build/MergeMate-0.6.0-arm64.zip | cut -d' ' -f1)
intel=$(shasum -a 256 build/MergeMate-0.6.0-x86_64.zip | cut -d' ' -f1)
cat > build/mergemate.rb <<CASK
cask "mergemate" do
  arch arm: "arm64", intel: "x86_64"
  version "0.6.0"
  sha256 arm: "$arm", intel: "$intel"
  url "https://github.com/$slug/releases/download/v#{version}/MergeMate-#{version}-#{arch}.zip"
  name "MergeMate"
  desc "Desktop companion for pull requests and GitHub Actions"
  homepage "https://github.com/$slug"
  depends_on macos: ">= :sonoma"
  depends_on formula: "gh"
  app "MergeMate.app"
  binary "#{appdir}/MergeMate.app/Contents/Helpers/mergemate"
end
CASK
