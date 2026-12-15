# Contributing

Use macOS 14+ and Xcode with Swift 5.10 or later. There are no third-party runtime dependencies.

1. Run `bash test.sh`. Tests are offline by default. The integration test is skipped unless you explicitly set `MERGEMATE_LIVE=1` on a Mac configured with projects and a working gh session. Never use live mode in public CI.
2. Run `bash build.sh` and `open build/MergeMate.app --args --demo`. Use the app bundle for notifications and login testing.
3. Keep GitHub access read-only. Add tests for model changes and translate visible strings in English and Portuguese. Use `xcrun swift-format format -i -r Sources Tests` with a recent Xcode.
4. Check both appearances and reduced motion. Use fictional data for screenshots. Run `bash scripts/artwork.sh` with ffmpeg on PATH to regenerate the icons, screenshots and GIF.
5. Send a focused PR describing expected behavior, verification and any limitations. Include only public sample data.

MateCore is the shared Foundation layer and MateCLI contains terminal and stdio clients. The macOS executable separates App (panels, lifecycle and shortcuts), Features (SwiftUI), Models (classification, ranges, demo fixtures and translations), and Services (gh processes, preferences, polling and notifications). Tests live in Tests/MergeMateTests.

Contribute a data-only skin under docs/skins or sanitized adapter fixtures. See docs/INTEGRATIONS.md. Discuss changes to permissions, networking or stored data before implementing them.
