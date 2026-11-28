# UsiShogi

## Overview

UsiShogi is a SwiftUI iOS app scaffolded with XcodeBuildMCP.

## Project Layout

- `UsiShogi.xcworkspace` — build/open this workspace (scheme: `UsiShogi`)
- `UsiShogi.xcodeproj` — thin app shell project
- `UsiShogi/` — app entry point, assets, and test plan
- `UsiShogiPackage/` — SwiftPM package holding the app code (`Sources/UsiShogiFeature`) and unit tests (`Tests/UsiShogiFeatureTests`)
- `UsiShogiUITests/` — XCUITest UI tests
- `Config/` — xcconfig build settings and entitlements

Put feature code in `UsiShogiPackage/Sources/UsiShogiFeature` and keep the app target a thin shell.

## Default iOS verification: Simless

Use [Simless](https://github.com/abacusai/simless) for the default iOS inner loop on an Apple Silicon Mac with Xcode 26 or later. It runs the iOS app on the Mac without opening a window or booting a simulator. This is an optional local tool, not a project-generation or generated-app CI dependency; the repository's template integration test can opt into it separately.

Install Simless once per machine using the upstream source build:

```sh
git clone https://github.com/abacusai/simless "$HOME/simless"
swift build -c release --package-path "$HOME/simless"
mkdir -p "$HOME/.local/bin"
ln -s "$HOME/simless/.build/release/simless" "$HOME/.local/bin/simless"
```

Ensure `$HOME/.local/bin` is on `PATH`. Use the generated standalone `UsiShogiSimless` scheme, not the workspace scheme. The template adds a project-level local-package reference and this scheme because Simless accepts `.xcodeproj`, not `.xcworkspace`; the ordinary workspace scheme and test plan remain available for Xcode.

```sh
# Once per checkout:
simless init --project UsiShogi.xcodeproj --scheme UsiShogiSimless

simless up
simless render all --matrix
screenshots=$(mktemp -d)
simless render root --png "$screenshots/"
simless test ui
```

`simless init` writes `.simless.json`, the render kit and fixtures, and the app launch hook; follow any project-file instructions it prints. Read the accessibility tree from `simless render`, open the PNG, and use `simless act <fixture> tap "<label or #id>"` (also `type` and `swipe`) to exercise a view. Add deterministic fixtures to `SimlessFixtures.swift` for important screens and states; after edits, use `simless reload --render <fixture>`. Renders run on macOS and are not pixel-identical to an iOS device: system UI, StoreKit, HealthKit, pickers, microphone recording, and other native integrations still need a simulator.
Run `simless down` when you finish the session to stop the app.

## Local simulator E2E

Use a dedicated simulator for final rendering and native integration checks. List the installed device types and iOS runtimes, then create a simulator using available identifiers (the command below is an Xcode 26 example; substitute IDs from the listing if needed):

```sh
xcrun simctl list devicetypes
xcrun simctl list runtimes
SIMULATOR_UDID="$(xcrun simctl create UsiShogi-E2E com.apple.CoreSimulator.SimDeviceType.iPhone-17 com.apple.CoreSimulator.SimRuntime.iOS-26-0)"
```

Keep the returned UDID for subsequent runs. Optionally install [SimSlim](https://github.com/MobAI-App/simslim) and explicitly slim only this dedicated simulator; the template never applies slimming automatically:

```sh
brew install mobai-app/tap/simslim
simslim on "$SIMULATOR_UDID"
```

Run the existing XCUITest target on that simulator:

```sh
xcodebuild test -workspace UsiShogi.xcworkspace -scheme UsiShogi \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -only-testing:UsiShogiUITests -skipMacroValidation CODE_SIGNING_ALLOWED=NO
```

`simslim on` changes services on the selected simulator and may reboot it. Keep services required by your tests (for example `--except store,web` for StoreKit/push or universal links), then restore it with `simslim off "$SIMULATOR_UDID"`. Skip the SimSlim commands to run the same XCUITest suite on an unslimmed dedicated simulator.


## Xcode tooling

- If using XcodeBuildMCP, use the installed XcodeBuildMCP skill before calling XcodeBuildMCP tools.
- Use the `xcodebuildmcp` CLI for XcodeBuildMCP operations.
- Install it if missing: `brew tap getsentry/xcodebuildmcp && brew install xcodebuildmcp`, or `npm install -g xcodebuildmcp@2.7.0`.
- Previews: the `xcode` MCP server (`xcrun mcpbridge`) renders SwiftUI previews with `RenderPreview`; `BuildProject`, `RunAllTests`, and `RunSomeTests` build and test the open workspace. It needs Xcode 26.3+, `UsiShogi.xcworkspace` open in Xcode, and Xcode > Settings > Intelligence > "Allow external agents to use Xcode tools". If it is unavailable, ask the user to enable it and continue with the `xcodebuildmcp` CLI.

## End-to-End Testing

- Persist end-to-end UI tests in the `UsiShogiUITests` target as XCTest test cases driving the app through XCUIAutomation (`XCUIApplication`, `XCUIElement`). `import XCTest` provides these APIs; don't add a separate `XCUIAutomation` link or import.
- Use `simless test ui` first; use the local simulator command above for native fidelity.
- For end-to-end tests of App Intents and system integrations, use [AppIntentsTesting](https://developer.apple.com/documentation/AppIntentsTesting) to run tests out of process without occupying the screen.

## SwiftUI skill

- The pinned `swiftui-pro` skill includes iOS 27 and Swift 6.4 guidance. The generated deployment targets in `Config/*.xcconfig` are iOS 18.4 / macOS 15.4; check availability and use `if #available` (or deliberately raise the relevant deployment target) for newer OS APIs.
- Apple developer documentation pages are available as Markdown by appending `.md` to their URL.

## Formatting

- Run `swift format format --in-place --recursive UsiShogi UsiShogiPackage/Sources UsiShogiPackage/Tests UsiShogiPackage/Package.swift UsiShogiUITests` (also runs automatically via the Claude Code / OMP post-edit hooks).

## GitHub Actions

- Workflows live in `.github/workflows/`. Lint workflow changes with [`actionlint`](https://github.com/rhysd/actionlint) when it is installed. In private repositories, `.github/actionlint.yaml` declares the self-hosted ARC runner label (`arc-runner-*`) used by `runs-on`; keep the two in sync instead of switching `runs-on` to a hosted label.
- Follow the `github-actions-hardening` skill when writing or reviewing workflows: keep `permissions:` minimal and pass untrusted `${{ github.event.* }}` values through `env:` instead of interpolating them into `run:`.
- Inspect CI from the terminal with `gh pr checks`, or find a run with `gh run list` and read its failures with `gh run view <run-id> --log-failed` (the run ID is required outside an interactive terminal).
- GitHub docs index for agents: https://docs.github.com/llms.txt

## MCP servers

Configured in `.mcp.json` (read by Claude Code and OMP):

- `xcode`: Xcode's built-in MCP (build, test, previews, debugger, simulator). Requires Xcode 26.3+, the workspace open in Xcode, and external agents allowed in Xcode > Settings > Intelligence

## Agent skills

Pinned copies in `.claude/skills/` (read by Claude Code and OMP):

- `swiftui-pro` (`twostraws/SwiftUI-Agent-Skill@f2920b63995263f57b3e198674e89a602efba6d2`)
- `github-actions-hardening` (`github/awesome-copilot@227949a7542a55d2155c00e7cdb998d9a0fee4f3`)
