# Relay Companion

Relay Companion is a menu-bar macOS app and Notification Center widget for the local [Relay](https://github.com/YannickHerrero/relay) control plane. It reports Relay, worker, Tailscale Serve, and Codex account usage status and exposes safe Start, Stop, Rebuild & restart, and Refresh controls.

## Requirements

- macOS 14 or newer on Apple silicon
- Xcode 26 and an Apple Development signing identity
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- Relay at `~/dev/relay` by default
- Relay's Node.js, pnpm, Codex, and Tailscale prerequisites

## Build and test

```bash
make generate
make build
make test
# or all verification:
make check
```

The generated Xcode project and Derived Data are intentionally ignored. The signed development app is produced at:

```text
DerivedData/Build/Products/Debug/Relay Companion.app
```

## Installation

Installation is a separate release action. After building and quitting an older copy, copy the app to `/Applications`, launch it once, and leave **Launch Relay Companion at login** enabled in Settings. The app registers itself as a login item only when it runs from `/Applications`.

Then add the widget:

1. Open Notification Center.
2. Choose **Edit Widgets**.
3. Search for **Relay Control**.
4. Add the medium widget.

The app has no Dock icon. Use its Relay icon in the menu bar for settings, status, controls, and command errors.

## Controls

- **Start** runs Relay's `make start`, starting its production LaunchAgent and exact Tailscale Serve configuration.
- **Stop** runs `make stop`, unloading only the Relay-owned LaunchAgent and removing only Relay's Serve configuration.
- **Rebuild & restart** stops Relay, runs its production build, and starts it again. A failed build leaves Relay stopped and reports the failure.
- **Refresh** reloads Relay status and forces a Codex usage refresh.

Relay processes using the configured port outside the Relay-owned LaunchAgent are shown as **Running outside Companion**. Stop and rebuild controls are disabled so the widget cannot kill an unrelated terminal development session.

The Relay repository path is configurable in Settings. Widget actions are fixed enums; the widget cannot provide shell text or arbitrary arguments.

## Codex usage

Relay Companion starts the configured `RELAY_CODEX_COMMAND` and calls the local Codex App Server method:

```text
account/rateLimits/read
```

It displays up to two reported windows, their used percentage, and relative reset time. Common windows are labeled **5-hour** and **Weekly**. Only plan type, percentages, durations, and reset timestamps are retained in memory. Authentication tokens and reset-credit details are never stored or exposed, and Relay Companion never consumes a reset credit.

Codex usage is refreshed at most every five minutes unless Refresh is selected. The integration is experimental and degrades to **Usage unavailable** if the Codex protocol changes.

## Widget refresh behavior

The menu-bar app refreshes Relay status every ten seconds and serves its current non-sensitive snapshot to the sandboxed widget. WidgetKit requests a new timeline approximately every five minutes, but macOS may throttle refreshes. Relative reset labels continue to update through SwiftUI's date rendering.

Relay Companion must remain running for actions and fresh status. App Intents wake the login-item app and communicate over a loopback-only service on `127.0.0.1:43128`. Mutation requests require the companion intent header and reject browser `Origin` headers. No action endpoint is exposed through Tailscale.

This loopback bridge replaces the initially planned App Group because this Mac has a signing identity but no Xcode developer account or macOS provisioning profiles configured. It keeps local builds signed and testable without weakening the widget sandbox. If provisioning is configured later, the transport can be replaced without changing the status or action contracts.

## Logs and troubleshooting

Relay lifecycle logs:

```text
~/.relay/logs/service.log
~/.relay/logs/service-error.log
```

Last command run by Relay Companion:

```text
~/.relay/logs/companion-last-command.log
```

Useful checks:

```bash
cd ~/dev/relay
make status
make status-json
codex login status
```

If widget controls report that the companion did not respond, open **Relay Companion.app** once and verify that its menu-bar icon appears. Real Notification Center interaction, login behavior after a reboot, and macOS authorization dialogs require manual verification.

See [`docs/architecture.md`](docs/architecture.md) for process and trust-boundary details.
