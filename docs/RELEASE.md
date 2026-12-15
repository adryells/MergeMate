# Release checklist

Run the offline suite and `bash scripts/release.sh` on macOS. The native build produces a ZIP and SHA-256 file under build/. The default signature is ad hoc. CI artifacts are intended for testing. Keep the bundle identifier stable for preferences and sign with a consistent Developer ID for public releases.

For a public binary, use a Mac with a Developer ID Application identity and a previously configured notarytool Keychain profile. Export SIGN_IDENTITY and NOTARY_PROFILE in that shell and run the release script. This requests Apple notarization, staples the ticket and rebuilds the archive. Never commit certificates, passwords or profiles. Verify with `spctl --assess --type execute --verbose build/MergeMate.app` and test the downloaded ZIP on a clean Mac before publishing. Check the product name, license attribution and release notes. Publish only with maintainer approval.

To prepare a Homebrew tap after distributing notarized ZIPs for both CPU architectures, run `bash scripts/cask.sh OWNER/REPO` with the actual release slug. Place both matching release ZIPs in build/ first. The script generates a local cask only. Review it against the public v0.6.0 release and test it before opening a tap PR.

Source packages can be generated with `bash scripts/source.sh`. They exclude local output, preferences and Git metadata.
