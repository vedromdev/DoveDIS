# PingPulse

> **Disclaimer.** This app does not extract any data from the user. The only data
> that is used is the data produced when you run a speed test, a DNS lookup, a
> ping or any other test. That data goes only to the service provider that runs
> that service (for example the speed-test or DNS server you chose). It is not
> sent to me personally.

[![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue)](https://github.com/vedromdev/DoveDIS)
[![Swift](https://img.shields.io/badge/Swift-5-orange)](https://swift.org)
[![DIS](https://img.shields.io/badge/DIS-v2.0-8FA8C8)](https://github.com/vedromdev/DoveDIS)
[![Tests](https://img.shields.io/badge/tests-20541%20passing-brightgreen)](https://github.com/vedromdev/DoveDIS)
[![Release](https://img.shields.io/github/v/release/vedromdev/DoveDIS)](https://github.com/vedromdev/DoveDIS/releases)

> A macOS network intelligence app. Measures your internet, detects censorship and
> manipulation, and scores it honestly with the **Dove Internet Score (DIS v2.0)**.
> Speed can never buy forgiveness for censorship, packet loss, instability or
> provider manipulation. A fast cage is still a cage.

PingPulse runs on your Mac, stores its data on your Mac, and never asks for an
account. It bundles eleven tools in one window: ping, DNS, censorship scanner,
bandwidth hogs, ping reducers, game latency, speed test, V2Ray client, DIS,
custom tabs and VPN helpers.

---

## Table of contents

- [Why PingPulse](#why-pingpulse)
- [Screenshots](#screenshots)
- [Feature tour](#feature-tour)
- [Dove Internet Score (DIS v2.0)](#dove-internet-score-dis-v20)
- [Architecture](#architecture)
- [Privacy](#privacy)
- [Build from source](#build-from-source)
- [Open from a release](#open-from-a-release)
- [Data stored on your Mac](#data-stored-on-your-mac)
- [Tests](#tests)
- [Troubleshooting](#troubleshooting)
- [Contributing](#contributing)
- [Requirements](#requirements)

---

## Why PingPulse

Most speed tests answer one question: "how fast is my download?" That is not
enough. A connection can be fast and still be filtered, throttled, manipulated
or unstable. PingPulse answers the real questions:

- Do international services actually open?
- Is DNS being poisoned or hijacked?
- Can VPN protocols and QUIC get through?
- Is the speed-test endpoint favoured over neutral traffic?
- Does latency explode under load (bufferbloat)?
- Does the provider deliver what the plan promises?
- How does the provider behave over a full month?

The result is one number from 0 to 100, plus the evidence behind it.

---

## Screenshots

Every number in the app is tappable and opens the raw inputs behind it. Personal
identifiers (IP address, location, provider, data centre) are redacted in these
images.

| | |
|---|---|
| ![Score](Screenshots/Dove-01-SCORE.png) | ![Evidence](Screenshots/Dove-02-EVIDENCE.png) |
| ![Sub-indices](Screenshots/Dove-03-SUB-INDICES.png) | ![Censorship](Screenshots/Dove-04-CENSORSHIP.png) |
| ![DNS](Screenshots/Dove-05-DNS.png) | ![Gaming](Screenshots/Dove-06-GAMING.png) |
| ![Honesty](Screenshots/Dove-07-HONESTY.png) | ![History](Screenshots/Dove-08-HISTORY.png) |
| ![Provider](Screenshots/Dove-09-PROVIDER.png) | ![Debug](Screenshots/Dove-10-DEBUG.png) |
| ![Probe settings](Screenshots/Dove-11-Probe-settings.png) | ![Raw inputs](Screenshots/Dove-12-Raw-inputs-sheet.png) |

---

## Feature tour

### Ping Lab

Enter host names or IP addresses. PingPulse sends probes and reports round-trip
time, packet loss and jitter. Save host lists and re-run them. Results feed the
DIS latency and stability sub-indices.

### DNS Lab

Benchmarks a pool of public resolvers (Cloudflare, Google, Quad9, OpenDNS,
AdGuard, NextDNS, Control D, Mullvad and others). For each resolver it measures
lookup time and success rate. It compares answers from different resolvers: a
disagreement can mean poisoning or hijacking. A result is marked
`DIFFERENT (GEO-DNS)` when the difference is explained by geography or a
private address, so geo-CDN answers are not counted as poisoning.

### Access scanner (censorship)

Probes 42 fixed public targets across categories: news and media, social
networks, search, video, messaging, developer tools, app stores, VPN providers
and circumvention tools. For each target it records DNS result, TCP connect, TLS
handshake and HTTP response. Flags: DNS poisoning, IP blocking, SNI reset, block
pages, throttling, timeouts, MITM. Output is a per-category blocked fraction
and a worst-category blocked fraction. These feed the freedom pillar of DIS.

### Bandwidth Hogs

Shows which processes use the most bandwidth on your Mac, with a whitelist for
apps you want to ignore. Useful to spot a download or sync that is eating your
link.

### Ping reducers and Tweaks

A set of macOS network tweaks (for example delayed ACK). Apply them and
re-measure to see if they help on your link. Before and after numbers are shown.

### Game latency

Measures round-trip time, jitter and packet loss for real-time traffic, plus NAT
type and inbound port success. These feed the gaming pillar of DIS.

### Speed test

Sustained downloads and uploads against several public endpoints (Cloudflare,
OVH Canada, Hetzner USA). Reports throughput in Mbps and ping. Uses a 25 MB
transfer so the number reflects sustained speed, not a short burst. Results feed
the performance and honesty pillars of DIS.

### V2Ray client

Import V2Ray profiles from share links (VLESS, VMess, Trojan, Shadowsocks,
WireGuard, Hysteria, Hysteria2, TUIC, AnyTLS). PingPulse builds the Xray-core
or sing-box config, runs the proxy, and tests each profile with a URL test.
Reports which profiles work, latency, and the fastest one. Ping all configs at
once; results persist across restarts.

### Dove Internet Score (DIS v2.0)

See the dedicated section below.

### Custom tabs

Create tabs of two kinds: a website tab (embedded browser) or a notes tab (text
you type and save). Tabs live in collections in the sidebar. Drag a tab from one
collection to another, rename collections, create new ones. Layout is saved.

### Settings

Theme and accent colour, sidebar layout, ping sample count, DNS domain count,
access concurrency, V2Ray SOCKS/HTTP ports, auto-test, bypass private networks,
DIS probe opt-ins, scheduled runs, aggregated uploads, advertised plan speeds,
domestic URL. Stored in `UserDefaults`.

---

## Dove Internet Score (DIS v2.0)

DIS is a pure function: raw measurements in, one score out. Nothing else in
PingPulse computes a score. The algorithm is versioned (`DIS v2.0`) and the
version is stored with every session. The pure module lives in
`PingPulseSource/DISCore.swift` and has no I/O, no UI and no platform calls.

### Pipeline

1. **Raw vector.** About 90 fields: local link (gateway RTT, loss), DNS,
   censorship probes, protocol freedom, throughput, latency, jitter, loss
   process, reliability, gaming, web/video, IPv6/MTU, honesty, temporal
   behaviour, evidence volume.
2. **Validation.** Fractions clamped to 0..1, percentages to 0..100, negative or
   non-finite values rejected. Impossible values (bad NAT type, zero advertised
   speed) rejected.
3. **Sub-indices.** About 30 sub-indices computed with utility curves (speed,
   latency, loss, jitter, bad fraction, good ratio) and aggregated with a power
   mean plus a worst-case (CVaR) term. Examples: `service_access`,
   `dns_integrity`, `intl_download`, `loaded_latency`, `loss_process`,
   `game_latency`, `advertised_delivery`, `speedtest_inflation`.
4. **Pillars.** Five pillars group the sub-indices with fixed weights:
   freedom 0.35, performance 0.25, stability 0.20, gaming 0.10, honesty 0.10.
5. **Interactions.** Six cross-effects multiply the score down when problems
   combine (censorship with DNS poisoning, bufferbloat with weak upload, and
   others). The interaction factor is never below 0.85.
6. **Caps.** Hard ceilings for serious problems: whitelist mode, TLS
   interception, DNS poisoning, core-service blocking, protocol blocking, high
   packet loss, connection failures, speed-test prioritisation, extreme
   bufferbloat. A cap is `100 - (100 - cap) * confidence`, so thin evidence
   softens it.
7. **Confidence.** From probe counts, session count, endpoint diversity and
   inconclusive fraction. Low confidence widens the interval and lowers the score
   slightly.
8. **Final score.** `clamp(cap - 2.5 * (1 - confidence), 0, 100)`, rounded to
   2 decimals. Interval is `score ± (1.5 + 11*(1-confidence) + 6*inconclusive)`.
9. **Verdict and flags.** A verdict band from "Shutdown / hostile network" to
   "Free & excellent — rare", plus flags such as `DNS POISONING`,
   `SNI BLOCKING`, `FAKE SPEED`, `BUFFERBLOAT`, `IPV6 BROKEN`,
   `LOCAL BOTTLENECK`.
10. **Penalty waterfall.** For each pillar, the points you would recover if that
    pillar were perfect. Shows where the score is lost.
11. **Provider score (30-day truth).** A separate score from a month of
    sessions: median, p20, expected shortfall (worst 20%), peak-hour median,
    trend and evidence (sessions and days observed). Runs flagged as a local
    bottleneck are excluded; if a group has only those, the record is marked
    `LOCAL LINK — REFERENCE ONLY`.

Partial modules keep neutral defaults and lower confidence instead of being
silently dropped, so a missing measurement cannot inflate the score.

### Anchors

| Scenario | Expected DIS |
|---|---|
| Ideal uncensored fibre | 92.13 |
| Good uncensored connection | 76.32 |
| Fast but heavily censored | 27.83 |
| Slow but free and stable | 62.89 |
| Unstable censored mobile | 12.75 |
| Fake-speed provider | 51.21 |

All-perfect input scores 98.41. Catastrophic input scores 4.81. Seeded month
provider score is 9.42.

---

## Architecture

```
PingPulseSource/
  DISCore.swift          Pure DIS v2.0 algorithm (no I/O, no UI)
  DISProbe.swift         Probe runner: DNS, targets, throughput, latency
  DISService.swift       Orchestrates runs, validates Raw, stores sessions
  DISStore.swift         Storage, provider records, privacy manifest
  DISView.swift          10 DIS screens + raw-input sheet
  PingService.swift      Ping engine + Ping Lab model
  DNSLabView.swift       DNS benchmark UI
  AccessService.swift    Access / censorship scanner
  SpeedtestService.swift Speed test runner
  V2RayService.swift     V2Ray profile + proxy management
  V2RayModels.swift      Parsers and config builders (Xray, sing-box)
  VPNService.swift       VPN catalog, OpenVPN finder, connect helpers
  HogService.swift       Bandwidth hog monitor
  OptimizerAndGameServices.swift  Tweaks, game latency, ping reducers
  SettingsStore.swift    Settings + sidebar layout + custom tabs
  CustomTabView.swift    Embedded website / notes tabs
  EnvironmentService.swift Network environment detection
  SystemTools.swift      Shell, DNS client, probes, WireGuard probe
  AppViewModel.swift     Root view model, service wiring
  ContentView.swift      Sidebar + navigation
  Theme.swift            Colours, fonts, components
```

The DIS score is computed only in `DISCore.swift`. The service layer validates
input, runs probes and stores results. The view layer never computes a score.

---

## Privacy

DIS is on-device by default:

- Every score is computed and stored on this Mac.
- No account, no sign-in, no e-mail, phone number or user ID.
- No device ID, advertising ID, MAC address, cookies or browsing history.
- Probe packs are opt-in: DNS checks, TCP/TLS/HTTPS requests to 42 targets,
  QUIC and port probes. They hit a fixed public list. Off by default.
- Scheduled hourly runs are opt-in. Skipped in Low Power Mode and when battery
  is below 20% and not charging.
- Aggregated uploads are opt-in. Only the 30-day provider record is sent, once
  per day: provider name, access type, city-level region at most, counts and
  scores. No sessions, targets, identifiers or precise location. Without an
  endpoint, the payload stays local.

The privacy manifest is code, not a document: `DISPrivacy.manifest` in
`DISStore.swift`, and a purity audit in the tests checks that no forbidden
tokens (`CLLocation`, `ASIdentifierManager`, `IDFA`, `MACAddress`,
`browsingHistory`, `WKWebView`, `HTTPCookieStorage` and others) appear in the DIS
source.

---

## Build from source

Requirements: macOS 14+, Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/vedromdev/DoveDIS.git
cd DoveDIS
./build.sh
open PingPulse.app
```

`build.sh` compiles the Swift sources, bundles the fonts (Fraunces, Space
Grotesk, IBM Plex Sans, JetBrains Mono) and the Xray-core / sing-box binaries,
writes `Info.plist`, and ad-hoc signs the app. The result is `PingPulse.app` in
the project root.

---

## Open from a release

1. Go to https://github.com/vedromdev/DoveDIS/releases
2. Download `PingPulse-Improved.zip` from the latest release.
3. Unzip it.
4. Open `PingPulse.app` (right-click then Open the first time, to pass
   Gatekeeper).

The app is ad-hoc signed, so macOS may warn on first launch.

---

## Data stored on your Mac

All data stays on this Mac by default.

| What | Where |
|---|---|
| Settings and tabs | `UserDefaults`, domain `com.pingpulse.mac` |
| Ping hosts | `pp_ping_hosts` |
| V2Ray profiles and ping results | `pp_v2ray_profiles`, `pp_v2ray_pings` |
| Speed-test history and custom servers | `pp_speedtest_history`, `pp_speedtest_custom_servers` |
| DIS sessions (up to 400) | `~/Library/Application Support/PingPulse/dis/sessions.json` |
| Provider records | Derived from DIS sessions |
| Game / hog whitelist and focus app | `pp_hog_whitelist`, `pp_game_focus` |
| DIS settings | opt-in probes, scheduled runs, uploads, endpoint, plan speeds, domestic URL |

---

## Tests

```sh
./Tests/run_tests.sh
```

The tests cover the pure DIS v2.0 module (calibration anchors, 300 random
vectors against the Python reference, monotonicity, bounds, intervals, partial
modules) and a privacy/purity audit of the DIS source. Latest result:
`20541 passed, 0 failed`.

---

## Troubleshooting

- **macOS says the app is damaged or from an unidentified developer.**
  Right-click `PingPulse.app` and choose Open, then confirm. The app is
  ad-hoc signed.
- **V2Ray profiles do not connect.** Make sure `xray` or `sing-box` is bundled
  in `PingPulse.app/Contents/Resources/bin/`. Re-run `./build.sh`.
- **DIS run takes a long time.** A full run probes 42 targets, DNS, throughput
  and latency. Expect a few minutes. Opt-in probe packs must be enabled in
  Probe settings.
- **No internet during build.** `build.sh` needs the macOS SDK and Swift
  compiler only; it does not download dependencies.

---

## Contributing

Issues and pull requests are welcome. When changing the DIS algorithm, keep the
pure module in `DISCore.swift` free of I/O and platform calls, and add a test
in `Tests/main.swift` for any new behaviour. Run `./Tests/run_tests.sh` before
submitting.

---

## Requirements

- macOS 14.0 or later
- Apple Silicon (arm64) for the provided build
- Xcode command line tools for building from source