<div align="center">

![MergeMate companion moving from checks to merge](docs/demo.gif)

# MergeMate

**You ship code. MergeMate watches what happens next.**

Find the check that blocks a PR, hand evidence to your editor, and follow the deployment from your Mac. A read-only CLI and MCP server share the same decision engine.

[Quick start](#quick-start) · [Português](README.pt-BR.md) · [Contribute](CONTRIBUTING.md) · [Privacy](SECURITY.md)

Native SwiftUI + AppKit · macOS 14+ · GitHub CLI · MIT

</div>

Start with **Now** to see what needs a human decision. Open **Why is this here?** to examine the cause and scope. Snooze one revision for an hour or mute the item. Use ⌘K to jump to a project, workflow or PR.

| Decisions | Delivery |
| --- | --- |
| ![Required check, deployment and merge queue](docs/now.png) | ![One revision across three environments](docs/deliveries.png) |

Explicitly follow delegated work under **Agents**. Keep a floating summary or animated companion above your editor, or hide both. **Insights** charts CI by project and period. The GitHub connection is read-only. No hosted account is required.

| Pull requests | Actions |
| --- | --- |
| ![Demo PR showing a failed unit test](docs/pulls.png) | ![Demo run history and success chart](docs/actions.png) |

## Quick start

Install Xcode with Swift 5.10 or newer and the [GitHub CLI](https://cli.github.com/). In the source folder, run

```sh
bash build.sh
open build/MergeMate.app --args --demo
```

Demo uses fictional data and works offline without signing in. Press **Exit demo** to connect. With a running app, use its Demo button instead of launching another copy.

1. Run `gh auth login -h github.com` if you haven't signed in yet. Use the standard GitHub CLI credential store.
2. Add one or more GitHub.com links or owner/repo pairs. The app starts in Portuguese. Switch under **Aparência → Idioma / Language**.
3. Choose **Save and monitor**. Click a title to open GitHub. Click a counter to see its items. Use the two overlapping windows in the toolbar to bring the summary back.
4. For optional launch at login, quit the app, place it in Applications, then enable it from that copy.

Builds from source are locally signed. See [distribution](docs/RELEASE.md) for packaging, Apple signing and the Homebrew template.

## Terminal and MCP

Build the CLI with Swift 5.10 or later, including from a checkout without AppKit.

```sh
swift build -c release --product mergemate-cli
.build/release/mergemate-cli inbox --demo --json
.build/release/mergemate-cli context 1042 --demo
```

The app bundle also includes `Contents/Helpers/mergemate`. Pass `mcp --repo OWNER/REPO` for a read-only stdio server with a project allowlist. Use multiple --repo flags for multiple projects. Add --deploy or --agents only when you intend to share those records with your MCP client. The CLI report command writes a local event. It is not exposed to MCP.

**Context** previews selected evidence, verifies the current PR SHA before copying or exporting and supports optional on-device explanations. The Apple model requires macOS 26 and supported Apple Intelligence. The alternative uses explicitly selected Ollama models on loopback. These suggestions never decide readiness. See [integration guide](docs/INTEGRATIONS.md) and [security](SECURITY.md).

## Make it yours

- **Me** matches the original Actions actor or the PR author. Reruns and matching branches do not change authorship. Enable **Review requested** in Settings for a separate PR filter.
- **Actions** starts with the last three days. Select 24 hours, 3, 7 or 30 days, or an inclusive range of local calendar days. Dates use creation time. The chart follows the filtered list. The success share uses successes and failures only. Duration approximates creation to last update and includes queue time.
- **PRs** show failed and cancelled checks upfront. Repeated checks are grouped by workflow and name. Open individual GitHub links when available. A ready PR needs a successful CI rollup, a clean merge state, no draft, no known conflict and no outstanding review decision. GitHub remains authoritative.
- **Search and sort** within a tab by title, workflow, author, branch or #PR. Ordering applies within status sections. The app remembers the project, date range and sort. Each launch starts on Now with Me.
- **Companion** uses four skins and eight animated states. Click to open the panel and drag to move. Disable it with the face button. Bubbles fade automatically. Voice, sounds, notifications and global shortcuts are opt-in. Enable Control–Option–M to toggle the dashboard and Control–Option–R to refresh.
- **Presentation mode** hides the panel content, summary, robot and menu counts and suppresses new alerts. Use the shield before sharing. Demo is the safest option for public screenshots.

## Data and limits

Read-only access through gh. No analytics or cloud backend. The app checks every 30 seconds by default after a refresh ends. Four projects can refresh concurrently. A detected API limit delays the next automatic attempt by five minutes. Very large ranges take longer. The Actions cache is incremental in memory, reconciled every 15 minutes. A disconnected panel keeps its last successful results.

Actions are paginated in windows of up to 1,000 results. The monitor also loads the last 24 hours for the summary. Older runs outside the loaded period may not appear or trigger alerts. PR queries load 30 open PRs, up to 30 additional personal PRs and optionally 30 review requests per project. Job detail requests prioritize up to four personal runs per project per cycle. Totals refer to fetched data. GitHub may delay or omit checks and merge decisions.

## Roadmap

0.6.0 adds decision triage, deployments, agent events, rules, importable skins, CLI and MCP. Future work includes broader provider coverage and GitHub Enterprise support. See the [changelog](CHANGELOG.md).

[MIT license](LICENSE)
