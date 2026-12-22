# PingPulse

PingPulse is a macOS app (macOS 14+) that measures your internet connection and
turns the numbers into a plain score. It runs on your Mac, stores its data on
your Mac, and does not ask for an account.

The point of the app is to answer one question: "how good is my internet,
really?" That includes speed, but also whether it is being filtered, throttled,
manipulated or unstable, and how your provider behaves over a month. Speed can
never make up for censorship or a broken connection. A fast cage is still a cage.

PingPulse bundles several tools in one window:

- **Ping Lab** — ping your own hosts and see latency, loss and jitter.
- **DNS Lab** — benchmark DNS resolvers and detect poisoning or hijacking.
- **Access scanner** — probe a fixed list of public targets (sites, apps, stores,
  VPN protocols) and report what is blocked.
- **Hog monitor** — see which processes use bandwidth.
- **Ping reducers and tweaks** — apply macOS network tweaks and measure the
  effect.
- **Game latency** — latency, jitter and loss for real-time traffic.
- **Speed test** — sustained download and upload throughput.
- **V2Ray client** — import V2Ray profiles and test which ones work.
- **Dove Internet Score (DIS v2.0)** — the strict 0-100 score described below.
- **Custom tabs** — embed websites or keep notes inside the app.
- **VPN helpers** — catalog, setup and connect helpers (see last section).

## Screenshots

The DIS screens. Each number in the app is tappable and opens the raw inputs
behind it.

![Score](Screenshots/Dove-01-SCORE.png)
![Evidence](Screenshots/Dove-02-EVIDENCE.png)
![Sub-indices](Screenshots/Dove-03-SUB-INDICES.png)
![Censorship](Screenshots/Dove-04-CENSORSHIP.png)
![DNS](Screenshots/Dove-05-DNS.png)
![Gaming](Screenshots/Dove-06-GAMING.png)
![Honesty](Screenshots/Dove-07-HONESTY.png)
![History](Screenshots/Dove-08-HISTORY.png)
![Provider](Screenshots/Dove-09-PROVIDER.png)
![Debug](Screenshots/Dove-10-DEBUG.png)
![Probe settings](Screenshots/Dove-11-Probe-settings.png)
![Raw inputs sheet](Screenshots/Dove-12-Raw-inputs-sheet.png)

## Features in detail

### Ping Lab

You enter host names or IP addresses. PingPulse sends ICMP / TCP probes and
reports round-trip time, packet loss and jitter. You can save host lists and
re-run them. The results feed the DIS latency and stability sub-indices.

### DNS Lab

PingPulse benchmarks a pool of public DNS resolvers (Cloudflare, Google,
Quad9, OpenDNS, AdGuard, NextDNS, Control D, Mullvad, and others). For each
resolver it measures lookup time and success rate. It also compares answers from
different resolvers: if they disagree, the resolver may be poisoning or hijacking
DNS. The app marks a result as `DIFFERENT (GEO-DNS)` when the difference is
explained by geography or a private address, instead of calling it poisoned.

### Access scanner (censorship)

PingPulse probes 42 fixed public targets across categories: news and media,
social networks, search, video, messaging, developer tools, app stores, VPN
providers and circumvention tools. For each target it records DNS result, TCP
connect, TLS handshake and HTTP response. It flags DNS poisoning, IP blocking,
SNI reset, block pages, throttling, timeouts and MITM. The result is a per-
category blocked fraction and a worst-category blocked fraction. These feed the
freedom pillar of DIS.

### Hog monitor

Shows which processes use the most bandwidth on your Mac, with a whitelist for
apps you want to ignore. Useful to spot a download or a sync that is eating
your link.

### Ping reducers and tweaks

A set of macOS network tweaks (for example delayed ACK). PingPulse can apply
them and re-measure so you can see if they help on your link. The page shows
the before/after numbers.

### Game latency

Measures round-trip time, jitter and packet loss for real-time traffic, plus
NAT type and inbound port success. These feed the gaming pillar of DIS.

### Speed test

Runs sustained downloads and uploads against several public endpoints
(Cloudflare, OVH Canada, Hetzner USA). It reports throughput in Mbps and ping.
It uses a 25 MB transfer so the number reflects sustained speed, not a short
burst. Results feed the performance and honesty pillars of DIS.

### V2Ray client

You can import V2Ray profiles from share links (VLESS, VMess, Trojan,
Shadowsocks, WireGuard, Hysteria, Hysteria2, TUIC, AnyTLS). PingPulse builds
the Xray-core or sing-box config, runs the proxy, and tests each profile with
a URL test. It reports which profiles work, latency, and the fastest one. You
can ping all configs at once and keep the results across restarts.

### Dove Internet Score (DIS v2.0)

DIS is a pure function: raw measurements in, one score out. Nothing else in
PingPulse computes a score. The algorithm is versioned (`DIS v2.0`) and the
version is stored with every session.

Steps:

1. **Raw vector.** About 90 fields: local link (gateway RTT, loss), DNS, censorship
   probes, protocol freedom, throughput, latency, jitter, loss process, reliability,
   gaming, web/video, IPv6/MTU, honesty, temporal behaviour, evidence volume.
2. **Validation.** Fractions are clamped to 0..1, percentages to 0..100, negative
   or non-finite values are rejected. Impossible values (bad NAT type, zero
   advertised speed) are rejected.
3. **Sub-indices.** About 30 sub-indices are computed with utility curves (speed,
   latency, loss, jitter, bad fraction, good ratio) and aggregated with a
   power mean plus a worst-case (CVaR) term. Examples: `service_access`,
   `dns_integrity`, `intl_download`, `loaded_latency`, `loss_process`,
   `game_latency`, `advertised_delivery`, `speedtest_inflation`.
4. **Pillars.** Five pillars group the sub-indices with fixed weights:
   freedom 0.35, performance 0.25, stability 0.20, gaming 0.10, honesty 0.10.
5. **Interactions.** Six cross-effects multiply the score down when problems
   combine, for example censorship with DNS poisoning, or bufferbloat with weak
   upload. The interaction factor is never below 0.85.
6. **Caps.** Hard ceilings for serious problems: whitelist mode, TLS interception,
   DNS poisoning, core-service blocking, protocol blocking, high packet loss,
   connection failures, speed-test prioritisation, extreme bufferbloat. A cap is
   `100 - (100 - cap) * confidence`, so thin evidence softens it.
7. **Confidence.** From probe counts, session count, endpoint diversity and
   inconclusive fraction. Low confidence widens the interval and lowers the score
   slightly.
8. **Final score.** `clamp(cap - 2.5 * (1 - confidence), 0, 100)`, rounded to
   2 decimals. The interval is `score ± (1.5 + 11*(1-confidence) + 6*inconclusive)`.
9. **Verdict and flags.** A verdict band from "Shutdown / hostile network" to
   "Free & excellent — rare", plus flags such as `DNS POISONING`, `SNI BLOCKING`,
   `FAKE SPEED`, `BUFFERBLOAT`, `IPV6 BROKEN`, `LOCAL BOTTLENECK`.
10. **Penalty waterfall.** For each pillar, the points you would recover if that
    pillar were perfect. Shows where the score is lost.
11. **Provider score (30-day truth).** A separate score from a month of sessions:
    median, p20, expected shortfall (worst 20%), peak-hour median, trend, and
    evidence (sessions and days observed). Runs flagged as a local bottleneck are
    excluded; if a group has only those, the record is marked
    `LOCAL LINK — REFERENCE ONLY`.

Partial modules keep neutral defaults and lower confidence instead of being
silently dropped, so a missing measurement cannot inflate the score.

### Custom tabs

You can create custom tabs of two kinds: a website tab (embedded browser) or a
notes tab (text you type and save). Tabs live in collections in the sidebar. You
can drag a tab from one collection to another, rename collections, and create
new ones. The layout is saved.

### Settings

Theme and accent colour, sidebar layout, ping sample count, DNS domain count,
access concurrency, V2Ray SOCKS/HTTP ports, auto-test, bypass private networks,
DIS probe opt-ins, scheduled runs, aggregated uploads, advertised plan speeds,
domestic URL. Settings are stored in `UserDefaults`.

## Privacy

DIS is on-device by default:

- Every score is computed and stored on this Mac.
- No account, no sign-in, no e-mail, phone number or user ID.
- No device ID, advertising ID, MAC address, cookies or browsing history.
- Probe packs are opt-in: DNS checks, TCP/TLS/HTTPS requests to 42 targets,
  QUIC and port probes. They hit a fixed public list. Off by default.
- Scheduled hourly runs are opt-in. They are skipped in Low Power Mode and when
  battery is below 20% and not charging.
- Aggregated uploads are opt-in. Only the 30-day provider record is sent, once
  per day: provider name, access type, city-level region at most, counts and
  scores. No sessions, targets, identifiers or precise location. Without an
  endpoint, the payload stays local.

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

## Open the app from a release

1. Go to https://github.com/vedromdev/DoveDIS/releases
2. Download `PingPulse-Improved.zip` from the latest release.
3. Unzip it.
4. Open `PingPulse.app` (right-click → Open the first time, to pass Gatekeeper).

The app is ad-hoc signed, so macOS may warn on first launch.

## What data it tracks

All data stays on this Mac by default.

- **Settings and tabs**: theme, accent, sidebar layout, custom website and notes
  tabs (`UserDefaults`, domain `com.pingpulse.mac`).
- **Ping hosts**: saved host list (`pp_ping_hosts`).
- **V2Ray profiles and ping results**: profiles and last ping per profile,
  including fastest config (`pp_v2ray_profiles`, `pp_v2ray_pings`).
- **Speed-test history**: recent runs and custom servers
  (`pp_speedtest_history`, `pp_speedtest_custom_servers`).
- **DIS sessions**: each run's raw inputs and score, JSON at
  `~/Library/Application Support/PingPulse/dis/sessions.json` (up to 400 runs).
- **Provider records**: 30-day aggregated provider score, derived from DIS
  sessions. Local-bottleneck runs are excluded.
- **Game / hog whitelist and focus app**: `pp_hog_whitelist`, `pp_game_focus`.
- **DIS settings**: opt-in probes, scheduled runs, uploads, endpoint, advertised
  plan speeds, domestic URL.

## Tests

```sh
./Tests/run_tests.sh
```

The tests cover the pure DIS v2.0 module (calibration anchors, 300 random
vectors vs the Python reference, monotonicity, bounds, intervals, partial
modules) and a privacy/purity audit of the DIS source. Latest result:
`20541 passed, 0 failed`.

## VPN (helpers)

PingPulse includes a VPN section with a provider catalog (Windscribe, Mullvad,
Riseup and others), OpenVPN server finding, and connect helpers for WireGuard,
OpenVPN and IKEv2. It can probe whether a WireGuard UDP handshake reaches a
peer. OpenVPN and AmneziaWG connect require the binaries and credentials on
your machine; those paths are not testable without them.

## Requirements

- macOS 14.0 or later
- Apple Silicon (arm64) for the provided build
- Xcode command line tools for building from source