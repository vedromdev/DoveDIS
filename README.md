# PingPulse

PingPulse is a macOS app (macOS 14+) that measures your internet connection and
scores it with the Dove Internet Score (DIS v2.0). It combines four things in one
window:

- **Ping and connect tests** for your own hosts.
- **V2Ray config checks**: ping each saved V2Ray profile (Xray-core) and keep the
  working ones.
- **Speed tests**: download and upload throughput against several public endpoints
  (Cloudflare, OVH, Hetzner).
- **Dove Internet Score (DIS v2.0)**: a strict 0-100 score for the open internet.
  Speed can never make up for censorship, packet loss, instability or provider
  manipulation. Every number is tappable to show the raw inputs behind it.

The point of the app is to give you a plain, honest answer to "how good is my
internet, really?" — including whether it is being filtered, throttled, or
manipulated, and how your provider behaves over a month.

## Build from source

Requirements: macOS 14+, Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/vedromdev/parvaz.git
cd parvaz
./build.sh
open PingPulse.app
```

`build.sh` compiles the Swift sources, bundles the fonts and the Xray-core /
sing-box binaries, writes `Info.plist`, and ad-hoc signs the app. The result is
`PingPulse.app` in the project root.

## Open the app from a release

1. Go to https://github.com/vedromdev/parvaz/releases
2. Download `PingPulse-Improved.zip` from the latest release.
3. Unzip it.
4. Open `PingPulse.app` (right-click → Open the first time, to pass Gatekeeper).

The app is ad-hoc signed, so macOS may warn on first launch.

## What data it tracks

All data stays on this Mac by default.

- **Settings and tabs**: theme, accent, sidebar layout, custom website and notes
  tabs (stored in `UserDefaults`, domain `com.pingpulse.mac`).
- **Ping hosts**: your saved host list (`pp_ping_hosts`).
- **V2Ray profiles and ping results**: saved profiles and the last ping result per
  profile, including fastest config and per-profile status (`pp_v2ray_profiles`,
  `pp_v2ray_pings`).
- **Speed-test history**: recent runs and custom servers (`pp_speedtest_history`,
  `pp_speedtest_custom_servers`).
- **DIS sessions**: each run's raw inputs and score, stored as JSON at
  `~/Library/Application Support/PingPulse/dis/sessions.json` (up to 400 runs).
- **Provider records**: 30-day aggregated provider score, derived from DIS
  sessions. Runs flagged as a local bottleneck are excluded.
- **Game / hog whitelist and focus app**: `pp_hog_whitelist`, `pp_game_focus`.

## Privacy

DIS is on-device by default: no account, no sign-in, no device ID, advertising
ID, MAC address, cookies, or browsing history. Probe packs (DNS checks, 42
fixed public targets, QUIC and port probes, throughput tests) are opt-in.
Scheduled hourly runs and aggregated uploads are also opt-in. When uploads are on,
only the 30-day provider record is sent, once per day: provider name, access
type, city-level region at most, counts and scores. No sessions, targets,
identifiers or precise location are sent.

## Tests

```sh
./Tests/run_tests.sh
```

The tests cover the pure DIS v2.0 module (anchors, monotonicity, bounds,
intervals, partial modules) and a privacy/purity audit of the DIS source.
