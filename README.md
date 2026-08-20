# NetBar

A super-simple, low-overhead macOS menu-bar app that shows network I/O
activity as a 4-bar "signal strength" icon. Sums bytes/sec across
Ethernet-class interfaces (`en0` Wi-Fi, `en1+` Ethernet / Thunderbolt /
USB Ethernet adapters); skips loopback, VPN tunnels and other virtual
interfaces.

```
idle      1 bar     2 bars    3 bars
.   .    |   .    |   .    |   |
```

## Install (recommended)

```sh
./install.sh
```

Builds a release binary, wraps it in `NetBar.app`, ad-hoc signs it,
drops it in `/Applications`, and registers a `LaunchAgent` so it starts
automatically at every login. Look for the icon in your menu bar when
the script finishes. Re-run the script after pulling new changes.

```sh
./uninstall.sh
```

Stops NetBar, removes the `LaunchAgent`, and deletes the `.app`.

## Run without installing

```sh
swift run
```

Useful while developing — quit with `Cmd-Q` from the icon's menu. The
process dies when the terminal session ends.

## How it works

- Only `en*` (Ethernet-class: Wi-Fi, Ethernet, Thunderbolt, USB
  adapters) interfaces are summed. Loopback, VPN tunnels, AWDL,
  bridge interfaces and other virtual interfaces are skipped — which
  also avoids double-counting VPN traffic that passes through `en*`.
- Polling is **adaptive**:
  - **10 s** when nothing is happening.
  - **1 s** the moment any non-idle level is shown.
  - Returning to the 10 s schedule requires 3 consecutive idle
    samples, so one quiet second during a burst won't bounce it.
- Actual elapsed wall time is used to compute bytes/sec, so the rate
  stays correct across interval changes.
- Buckets: `< 1 KB/s`, `< 100 KB/s`, `< 5 MB/s`, `>= 5 MB/s`.
- Icons are pre-rendered at launch and reused via a cache — a level
  change is a dictionary lookup plus one image assignment.
- The `Timer` is the only thing awake between polls; with
  `setActivationPolicy(.accessory)` the app is otherwise fully idle.

## Tuning

Two constants at the top of `AppDelegate` in `Sources/NetBar/main.swift`:

| Constant              | Default | Effect                                  |
| --------------------- | ------- | --------------------------------------- |
| `slowInterval`        | `10.0`  | Seconds between polls when idle         |
| `fastInterval`        | `1.0`   | Seconds between polls while showing > 0 |
| `idleConfirmThreshold`| `3`     | Fast-idle samples needed to drop to 0   |

The thresholds in `tick()` (`< 1 KB/s`, `< 100 KB/s`, `< 5 MB/s`) are
also straightforward to adjust.

## Notes on the byte counters

Swift's view of `if_data` is the legacy 32-bit struct (counter fields
are `UInt32`), but the kernel actually writes 64-bit values into the
same slots — confirmed by `en0` reporting values past 2^32 in
practice. `getNetworkStats()` reads the raw bytes at offsets 64 and 72
to get the real numbers. This is a well-known Darwin quirk; `netstat`
and most third-party monitors do the same thing.


## coding and status

This was written with help of various ai agents.
I created this quickly just for personal use, not knowing much swift, and put here for future reference if i need something similar.

