# Relay Companion architecture

## Processes

Relay Companion has two signed targets:

1. **Relay Companion** is an unsandboxed, menu-bar-only app. It must be able to run the fixed Relay Make targets and the Codex executable. It registers as a login item after installation in `/Applications`.
2. **Relay Control** is a sandboxed WidgetKit extension with outbound network access limited by the macOS App Sandbox.

Relay itself remains a separate web and worker process pair managed by its user LaunchAgent. The companion never embeds Relay or accesses its owner session.

## Status flow

The app executes `make status-json` in the configured Relay repository and maps its versioned JSON into `CompanionSnapshot`. It separately queries `account/rateLimits/read` from a short-lived Codex App Server process. The combined snapshot contains no Relay password, session cookie, Codex token, or command input.

The app binds an HTTP/1.1 listener to `127.0.0.1:43128`. The widget fetches `GET /v1/status` for timeline entries. WidgetKit controls invoke `RelayControlIntent`, which wakes the app and sends one of four fixed action identifiers to `/v1/actions/*`.

Mutation requests:

- accept only POST;
- require `X-Relay-Companion-Intent: 1`;
- reject requests containing an `Origin` header;
- accept only `start`, `stop`, `rebuild-restart`, or `refresh`;
- return conflict while another action is active.

The listener is never bound to a LAN or Tailscale interface. Local processes running as the same macOS user already have equivalent access to the Relay repository and `make` commands.

## Action lifecycle

`RelayController` is main-actor isolated and marks an operation active before starting its asynchronous command. Further actions are rejected until the operation and subsequent status refresh finish. Status refreshes check the operation flag again after suspension so a late refresh cannot overwrite a visible Starting, Stopping, or Rebuilding state.

Commands run through `Process` without a shell and receive only:

```text
/usr/bin/make -C <configured Relay path> <fixed target>
```

Output is redirected to a local log file to avoid pipe deadlocks. Start and stop have 90-second limits; rebuild has a 30-minute limit.

## Relay safety boundary

Relay owns the lower-level lifecycle policy:

- production must already be built before Start;
- the LaunchAgent plist contains Relay ownership and repository markers;
- an unrelated plist or loaded job is not replaced;
- an unrelated Tailscale Serve configuration is not changed;
- an unmanaged process occupying Relay's port is reported but not killed;
- rebuild performs no Git command and does not stage, reset, or modify source files.

The companion presents these failures but does not weaken or duplicate those checks.

## Refresh and failure behavior

- Relay process status: every ten seconds while the app runs.
- Codex usage: at most every five minutes, or explicit Refresh.
- Widget timeline: requests a five-minute update policy; actual scheduling belongs to WidgetKit.
- Companion unavailable: widget renders a stopped/offline fallback and Start remains disabled until a valid production snapshot is available.
- Codex unavailable: Relay controls continue working while usage displays its error.
- Build failure: Relay remains stopped, Serve remains removed, and the widget reports Build failed.
