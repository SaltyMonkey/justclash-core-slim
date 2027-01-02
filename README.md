# JustClash Core Slim

[![Latest JustClash Core Slim stable release][core-stable-badge]][core-stable-release]
[![JustClash Core Slim Alpha prerelease][core-alpha-badge]][core-alpha-release]
[![Latest upstream Mihomo release][mihomo-upstream-badge]][mihomo-upstream-release]

[core-stable-badge]: https://img.shields.io/github/v/release/SaltyMonkey/justclash-core-slim?label=Core%20Stable&display_name=tag&sort=date
[core-stable-release]: https://github.com/SaltyMonkey/justclash-core-slim/releases/latest
[core-alpha-badge]: https://img.shields.io/github/v/release/SaltyMonkey/justclash-core-slim?label=Core%20Alpha&color=orange&display_name=tag&include_prereleases&filter=Prerelease-Alpha&sort=date
[core-alpha-release]: https://github.com/SaltyMonkey/justclash-core-slim/releases/tag/Prerelease-Alpha
[mihomo-upstream-badge]: https://img.shields.io/github/v/release/MetaCubeX/mihomo?label=Mihomo%20upstream&color=blueviolet&display_name=tag&sort=date
[mihomo-upstream-release]: https://github.com/MetaCubeX/mihomo/releases/latest

A compact, patched `mihomo` core for the JustClash project.

This build reduces binary size and dependencies, fixes known upstream issues,
and includes selected backports, memory and CPU optimizations, and targeted
features.

- **Reduced build footprint:** compiled without gVisor, removing optional mesh
  VPN and proxy protocols, HTTP `/debug` endpoints, controller core self-update,
  `BundleMRS.7z` extraction, and (on Alpha) the embedded `mihomo yq` CLI
  subcommand while skipping invalid or excluded nodes cleanly in proxy
  providers.
- **Memory, allocation, and hot-path efficiency:** 32 KiB HTTP/2 send scratch
  buffer cap and timer cleanup on closed connections, buffer-reusing `MRS`
  decoding, generation-cached `GEOSITE` matchers without retained raw slices,
  capped concurrency for cold GeoData loads, skipped per-miss rule tracking and
  unobserved `DEBUG` formatting, idle TPROXY UDP / WebSocket cleanup, and
  bounded provider and UI downloads.
- **DNS and transport stability:** DoQ dial coalescing and stream-ownership
  tracking, immediate DoT socket close on cancellation, DHCP DNS retry and error
  recovery fixes, `LookupIP4P` IPv4 panic and Teredo fixes, atomic Fake-IP
  persistence, SOCKS5 handshake `REP` and UDP slice-bound checks, gRPC (`gun`)
  per-stream cancellation on close, `407` HTTP proxy fixes, serialized
  WireGuard reloads, local socket-exhaustion retry stops,
  XHTTP/REALITY/uTLS/Vision updates (padding defaults, `packet-up` `GetBody`
  replay, default-on REALITY `X25519MLKEM768`, Vision
  concurrency/record-boundary/direct-read fixes, `DynamicRecordSizingDisabled`,
  fallback headers, and legacy `convert` User-Agent replacement on Alpha),
  controller HTTP/WebSocket hardening, and `custom-certificates` config support.
- **Providers, health checks, routing, and updaters:** deduplicated and capped
  health probes with synchronized proxy snapshots and failing-node checks before
  group refreshes, `url-test` / `fallback` / unexpected-status / `unified-delay`
  and extra-filter fixes, jittered provider refreshes and smarter
  backoff, sniffer zero-byte EOF handling, custom GeoDAT / `GeoIP.dat` compatibility, HTTP `2xx`
  checks on UI and initial geodata downloads, and resilient GEO update loops.
- **Added capabilities:** Lightweight `GET /connections/count` API, SOCKS5
  local DNS resolution (`resolve-destination`), `least-connections` and
  `time-rotation` load balancing, and `Last-Modified` / `If-Modified-Since`
  caching alongside `ETag`.

The core can also be used independently of JustClash with a `mihomo`-compatible
configuration, subject to the differences below. This is an unofficial version;
it is not affiliated with or maintained by MetaCubeX.

## Standalone use

Download the binary for your platform from Releases, unpack it and run it with
your configuration and data directory:

```sh
./mihomo -d ./data -f ./config.yaml
```

Standard proxy listeners, routing rules, DNS, fake IP, TPROXY, supported TUN
stacks, the controller API and web UI remain available. Hysteria 2, Shadowsocks
and Snell are supported.

## Removed functionality

To reduce binary size, external dependencies, and hot-path overhead on
resource-constrained targets, the following upstream components and behaviors
are excluded:

- **Mesh VPN integrations (`EasyTier`, `Tailscale`, `ZeroTier`):** excluded at
  compile time (Tailscale is also unavailable without `gVisor`). Built-in
  transports and tunnels such as WireGuard remain available.
- **Legacy and niche proxy protocols:** outbound support is excluded for
  `Hysteria 1` (including FakeTCP), `OpenVPN`, and `ShadowsocksR` (`ssr`), and
  both outbound and inbound support are excluded for `TrustTunnel` and
  `ShadowQUIC`. `Hysteria 2`, standard `Shadowsocks`, `Snell`, and all other
  built-in proxy protocols and listeners remain supported.
- **`gVisor` and the `mixed` TUN stack:** each target has a single build
  without `gVisor`. Configuration decoding restricts `tun.stack` to `system`
  and `mips`; configuring `gvisor` or `mixed` is rejected. This removes only the
  `mixed` TUN stack; the `mixed` HTTP/SOCKS5 inbound listener remains available.
- **HTTP `/debug` profiling endpoints:** `/debug/pprof/`, `/debug/vars`, and
  `PUT /debug/gc` are omitted from the controller router and return `404`, even
  with `log-level: debug`. Regular API routes, authentication, the web UI,
  `/memory`, and core `DEBUG` logging remain available.
- **Controller core self-update:** the core upgrade endpoint returns
  `403 Forbidden`. Update the core through JustClash or replace the binary
  manually; UI and GEO database updates remain available.
- **`BundleMRS.7z` archive extraction:** built-in 7-Zip extraction for
  `BundleMRS.7z` rule bundles is omitted. Rule providers configured with a
  bundle path receive an explicit error so fetching continues with ordinary local
  or remote rule-provider sources (including individual `.mrs` files).
- **Embedded `yq` CLI subcommand (`mihomo yq`, Alpha):** excluded with the
  `no_yq` build tag so `github.com/metacubex/yq` and its transitive dependencies
  are omitted from slim builds; invoking `mihomo yq` prints an explicit disabled
  error and exits non-zero.
- **Per-rule miss tracking:** top-level rule evaluation no longer updates
  `missCount` or `missAt` on non-matching checks, eliminating per-miss
  `time.Now()` calls and atomic writes. Miss counters remain `0`, while hit
  counters (`HitCount`, `HitAt`) and enabling/disabling rules remain unchanged.

### How excluded protocols and invalid nodes behave in configuration

Option structs for excluded protocols are preserved so YAML/JSON parsing reports
clear disabled-feature errors rather than confusing decode failures:

- **Explicit proxies or listeners:** referencing an excluded protocol directly
  under `proxies` or `listeners` fails configuration loading with an explicit
  disabled error before creating any resources.
- **Proxy providers (subscriptions):** nodes that fail to parse (including
  excluded protocols) are skipped with a warning log while valid nodes continue
  loading. If an update ends up with zero valid nodes, the update fails and
  retains the previous node list; provider `override` and top-level schema
  errors remain fatal.

## Added functionality

- **Xray JSON subscriptions:** proxy providers accept a single Xray config or
  an array of configs, either as plain JSON or encoded in Base64. The importer
  uses Xray routing rules and balancers to select proxy outbounds. Mihomo's
  own rules still control traffic. The provider's `User-Agent` stays unchanged,
  so the subscription server must already return Xray JSON for this to apply.
  If `dialerProxy` or `proxySettings.tag` points to a missing outbound,
  `blackhole`, or `block`, the provider warns and skips the node. Otherwise
  it drops the relay reference and connects to the proxy directly.
- **Lightweight connection-count API (`GET /connections/count`):** returns
  `{"count":N}` without building or serializing a snapshot of every open
  connection as `GET /connections` does, reducing allocation and CPU overhead
  when monitoring routers. Plain HTTP requests return a single JSON response;
  WebSocket upgrades push the count immediately and then every `interval` ms
  (default `1000`, accepted range `100`–`60000`). Invalid intervals fail with
  `400 Bad Request` before upgrading, disconnected streams exit promptly, and
  standard controller authentication applies.
- **Local destination DNS resolution for SOCKS5 (`resolve-destination`):**
  setting `resolve-destination: true` on a `socks5` outbound (defaults to
  `false`) resolves TCP destination hostnames through the core's main DNS
  resolver instead of letting the remote SOCKS5 server resolve them. It
  respects `ip-version` and clears the original hostname before the SOCKS5
  handshake so the server dials the resolved IP directly.
  `proxy-server-nameserver` still resolves the SOCKS5 server itself;
  `direct-nameserver` is not used for destination lookups, UDP keeps its
  existing behavior, and DNS transports use their bootstrap resolver before
  entering a local-resolving SOCKS5 outbound.
- **Least-connections balancing (`strategy: least-connections`):** selects an
  alive node in a `load-balance` group with the fewest active connections
  relative to its share (upstream PR #3328). Live TCP connections, live UDP
  sessions, and pending dial attempts are counted together (reserved when
  dialing starts and released on dial error or close). Dead members are skipped
  and ties rotate. Repeating a node in an explicit `proxies` list increases its
  weight proportionally unless deduplicated by filters. Does not pin sessions to
  one exit, does not measure latency or throughput, and rejects `hash-key`.
- **Time-based rotation (`strategy: time-rotation`):** New connections use
  the same healthy member for a fixed 10-minute window. The first connection
  after the window expires selects the next healthy member in group order
  and starts a new window. The next connection also advances the selection
  if the current member goes down or leaves the group. Open TCP connections
  and UDP sessions keep their original member. The group `interval` controls
  health checks.
- **Conditional HTTP caching with `Last-Modified` (`If-Modified-Since`):**
  alongside `ETag` (`If-None-Match`), when ETag caching is enabled, provider and
  resource downloads persist `Last-Modified` validators in the ETag cache
  (backwards-compatibly with existing entries) and send `If-Modified-Since` when
  cached validators match the stored content hash. Rotated validators refresh on
  `304 Not Modified` only when changed, empty headers are not persisted, and the
  global ETag flag uses atomic access.

## Other differences

- **Persistent fake IP:** mappings and allocation progress are saved together,
  including replacement cleanup. Restarting the core or reloading the same range
  no longer depends on a separate allocation checkpoint. A rejected reload
  with a different range preserves the active mappings. Persistence requires
  `profile.store-fake-ip: true` and a writable cache file. To retain it across a
  router reboot, keep the data directory on persistent storage: `/tmp` is cleared
  on reboot.
- **URL-test selection:** provider refreshes rebind the selected node to the
  current instance, the first candidate is included, tolerance arithmetic avoids
  overflow, and concurrent selection updates are synchronized.
- **Fallback selection:** if the saved proxy is absent after a provider refresh,
  the group uses its first alive proxy and preserves the saved selection for
  when that proxy returns.
- **Dial-failure health checks and proxy snapshots:** when dial failures trigger a health check in
  `url-test`, `fallback`, or `load-balance` (keeping `fallback` and
  `load-balance` UDP handling unchanged), the group probes the failing node first
  through the shared deduplicated probe controller (global cap `20`) and only
  refreshes that group's remaining filtered members if the failing node stays
  dead. `HealthCheck.proxies` updates are guarded by `hc.mu` and snapshotted
  once per check round (upstream PR #3239).
- **URLTest status and `unified-delay` handling:** unexpected final HTTP status
  codes return zero delay and an error while marking only that URL unhealthy
  (upstream PR #3648). With `unified-delay`, a failed or timed-out second
  `HEAD` keeps the elapsed time of the first `HEAD` instead of stretching the
  recorded delay to the timeout (upstream PR #3623).
- **Provider refreshes and retries:** An overdue provider refresh runs once at
  startup without delay. Scheduled proxy- and rule-provider refreshes (including
  non-overdue startup waits) and tripled failure backoff delays add `0%`–`5%`
  random jitter so updates do not fire early or align synchronously. Failed
  initial downloads and cache writes follow retry backoff. Automatic retries
  after HTTP `401`, `404`, `410`, or `429` wait half the configured provider
  `interval`, rounded up to whole seconds without extra jitter, while other
  retry delays triple after each successive failure up to the provider interval.
- **Provider download limits:** HTTP responses larger than the provider's
  `size-limit` are rejected from `Content-Length` before reading the body or
  before parsing, preserving the previous cache.
- **GeoDAT validation:** Valid custom GeoIP and GeoSite `.dat` files can omit the
  `CN` category. The updater decodes downloaded replacements before saving them.
- **GeoIP MMDB lookup:** Searching for `Country.mmdb`, `geoip.db`, or
  `geoip.metadb` preserves `GeoIP.dat` as `GeoipName` so GeoIP DAT verification
  and updates continue working alongside MMDB files (upstream PR #3275, with
  downstream tests).
- **GeoSite matcher caching:** `GEOSITE` rules cache their resolved domain
  matcher by cache generation, avoiding repeated global cache lookups and
  per-lookup allocations while preserving reloads via `ClearGeoSiteCache`
  (upstream PR #3433).
- **GeoData startup memory:** Raw GeoSite category domain slices are not retained
  after matcher compilation, and concurrent cold GeoIP/GeoSite loads are
  capped at two.
- **XHTTP compatibility:** corrected path/query handling, default padding and
  selected `sc-*` values for zero ranges, Xray defaults (`queryInHeader`,
  `x_padding`, `X-Padding`, `repeat-x`) for omitted `x-padding-obfs-mode` fields
  on both client and server (upstream PRs #3645 and #3647), and import of
  numeric/string ranges and download XMUX settings from `extra`.
- **Xray `raw` share links:** share-link conversion normalizes Xray's `raw`
  transport to `tcp` in `vless://`, `vmess://` (both AEAD URIs and legacy
  base64 JSON), and `trojan://`, enabling `headerType=http` handling on `raw`
  `vless://` and `vmess://` links while leaving omitted `trojan://` `network`
  fields unset.
- **REALITY defaults and version advertisement:** `support-x25519mlkem768` uses
  `*bool` and defaults to `true` when omitted in YAML or share links (explicit
  `false` still disables it for legacy servers; `downloadSettings` and Xray JSON
  import already set `true`). The client advertises `26.11.9` instead of
  `1.8.2` for server-side `minVer` checks. It verifies REALITY certificates using
  Ed25519/HMAC-SHA512. Xray's optional `mldsa65Verify` would require a separate
  REALITY certificate check in the client. The uTLS ML-DSA patch covers the
  standard TLS 1.3 `CertificateVerify` message.
- **VLESS Vision:** read/write and TLS filter state are synchronized, `Close`
  coordinates with `beginDirect()`, and `listener/sing_vless` `FrontHeadroom` is
  race-free (upstream PR #3386, Vision commit). Direct switching emits
  `commandPaddingDirect` only at complete inner TLS 1.3 application-data
  record boundaries (upstream PR #3578, adapting Xray-core PR #7452), and outer
  TLS direct reads are wrapped to avoid misreading a leading raw `0x15` byte as
  a TLS alert (read side of upstream PR #3696).
- **Controller behavior:** `/memory` reports actual usage from the first message
  (channel variants live under `patches/mihomo/alpha/` and
  `patches/mihomo/stable/` to stay compatible with upstream Alpha's `LocalClient`
  commits `1b9d959`/`59d8e46`).
  Individual proxy delay tests stop when their API request is cancelled, parse
  `timeout` as a signed 32-bit integer (matching group delay tests, upstream PR
  #3622), and return `504` only when `ctx` expired without a valid delay result
  (upstream PR #3623). Streaming WebSocket endpoints (`/connections`,
  `/connections/count`, `/traffic`, `/memory`, `/logs`) read client frames after
  hijack, answer `Ping`, ignore `Pong`, acknowledge `Close`, serialize writes,
  and bound control replies and count snapshots to 5 seconds (upstream PR #3624).
  Request headers and TLS handshakes have a 15-second timeout, idle keep-alive
  connections close after 2 minutes, and the header-size limit is 256 KiB.
  Active requests and streaming responses have no overall read/write timeout.
- **Startup logging:** Configuration milestones and successful controller,
  inbound, DNS, and TUN starts are written to standard output at `INFO`, even
  with `log-level: error` or `log-level: silent`. The TLS controller loads its
  client CA and ECH settings before opening the listener.
- **Debug logging:** The core skips formatting `DEBUG` messages when neither
  standard output nor controller log subscribers request them.
- **HTTP proxy authentication:** A `407` response closes the client connection
  when the request body remains unread.
- **WireGuard reloads:** A replacement device waits for the previous device to
  close before starting, including during overlapping reloads.
- **TPROXY UDP cleanup:** local sockets are released after 60 seconds of
  inactivity, with coordinated cleanup when sockets are replaced.
- **Connection retries:** local socket resource exhaustion stops repeated dial
  attempts instead of immediately retrying the same resource failure.
- **HTTP/2 memory use:** the request-body scratch-buffer limit is 32 KiB per
  sending stream (this is not a limit on request size or connection throughput).
  Channel-specific patches in `patches/http/stable/` (`http v0.1.8`) cover both
  `h2_bundle.go` and `http2/transport.go` and stop closed-connection idle and
  health-check timers; `patches/http/alpha/` (`http v0.2.1`) covers the unified
  `internal/http2/transport.go` client and stops its health-check timer on
  exit (idle timer management moved to `Transport.pool`).
- **SOCKS5 client checks:** `socks5.ClientHandshake` rejects non-zero `REP`
  reply codes with `socks5.Error(rep)` before reading the bound address
  (upstream PR #3673), and UDP decoding uses only the received bytes (`b[:n]`)
  to prevent negative lengths or stale buffer reads.
- **DoQ connection handling:** concurrent cold dials coalesce and stream
  ownership prevents errors on retired connections from evicting their
  replacement. On Alpha, `patches/mihomo/alpha/0042` is rebased onto upstream
  PR #3741 (`449589c`), keeping upstream's cancellation handling intact;
  `patches/mihomo/stable/0042` keeps the `v1.19.36` variant.
- **gRPC (`gun`) stream cancellation:** each stream derives a cancelable
  context from the transport context and cancels it on `RoundTrip` error or
  `Conn.Close()` so pending requests before response headers do not leak until
  transport shutdown (upstream PR #3212).
- **MRS loading:** binary readers reuse small buffers, and zstd decoding runs
  synchronously to reduce temporary allocations while loading rule providers.
  The binary format and loaded rule representation are unchanged.
- **Custom TLS certificates:** the configuration key is `custom-certificates`.
- **Sniffer `skipList`:** zero-byte `EOF` and closed pre-connects before the
  first payload byte do not populate the 600-second sniffing skip cache for a
  destination IP and port.
- **UI downloads:** External UI archive downloads require HTTP `2xx` responses,
  cap the archive size at 48 MiB, and reject ZIP or `tar.gz` archives with more
  than 10,000 entries.
- **GEO updates and initial downloads:** The periodic GEO updater keeps
  running even if startup timestamp lookup or the initial update fails
  (adapted from Citrus), retrying after half the update interval on failed
  updates. Initial geodata downloads require HTTP `2xx` responses before opening
  the target file, avoiding error pages on disk.
- **XHTTP HTTP/2 dial coalescing:** Concurrent cold or stalled HTTP/2 dials
  for XHTTP transports share one leading attempt per address with TCP-progress
  and backup-dial timers, so `reuse-settings` `max-connections` bounds
  underlying sockets as well as transports. `packet-up` body requests also set
  `request.GetBody` so `net/http` can retry `REFUSED_STREAM` rejections against
  servers with low `MAX_CONCURRENT_STREAMS`.
- **Browser User-Agents and fallback headers:** on Alpha, upstream PR #3725
  (`fb6f531e28`, adapting Xray-core PR #7725) tracks Chrome and Firefox two-week
  release cycles and fixes the missing space before `Edg/` in `MSEdgeUA`, and
  `patches/mihomo/alpha/0067b-replace-legacy-user-agents.patch` keeps reusing
  those generated User-Agents in `common/convert/util.go` instead of the legacy
  static Chrome 5–70 list (the original `0067` patch is in `patches/disabled/`).
  REALITY and JLS client fallbacks send browser navigation headers via
  `xhttp.TryDefaultHeadersWith(..., "nav")` instead of bare uTLS labels such as
  `Chrome`.
- **uTLS WebSocket ALPS and record sizing:** on Alpha, upstream PR #3724
  (`80aa9083e2`, adapting Xray-core PR #7539) drops both HTTP/2 ALPS extension
  codepoints in `BuildWebsocketHandshakeState` when WebSocket forces HTTP/1.1,
  keeping ECH outer ClientHellos intact (the original `0064` patch is in
  `patches/disabled/`). uTLS client constructors (including REALITY and JLS) set
  `DynamicRecordSizingDisabled = true` for application data (Xray-core PR #7661;
  handshake timeout and unconditional `close_notify` handling are unchanged).
- **Updated uTLS browser fingerprints:** `chrome` selects `HelloChrome_159`
  from five IDs (155, 156, 157, 158, 159) that share a Chrome 155-based
  ClientHello with `trust_anchors`. `edge` selects `HelloEdge_158` from two IDs
  (157, 158) that share the Chrome 155 spec without `trust_anchors`. `firefox`
  selects `HelloFirefox_162` from four IDs (156, 160, 161, 162) with the same
  ClientHello and a uniformly random GREASE ECH encapsulated key. `ios` selects
  `HelloIOS_26`, which reuses `HelloSafari_26_3`, and the `random` fingerprint
  pool chooses Chrome (65%), Safari (20%), Edge (10%), or Firefox (5%). uTLS keeps the private
  keys for secondary classical shares and shuffles the movable Chrome
  extensions uniformly with `crypto/rand`. The [uTLS patch headers](patches/utls)
  give the specific profile, capture, and implementation references.
- **Go 1.27 and ML-DSA:** Default builds use the MetaCubeX Go 1.27 fork.
  Chrome and Edge advertise ML-DSA-44, ML-DSA-65, and ML-DSA-87 on all
  supported Go versions, while standard TLS 1.3 connections advertise them in
  both `signature_algorithms` and `signature_algorithms_cert` and omit them
  when `MaxVersion` is below TLS 1.3. Client and `utls.Server` handshakes
  support ML-DSA on Go 1.27 and later while explicitly rejecting ML-DSA
  certificates, client mTLS keys, and `ServerKeyExchange` schemes below
  TLS 1.3; `generate_cert.go` also accepts `--mldsa`. The Firefox profile
  advertises ECDSA and RSA signature schemes.
- **uTLS ECH, resumption, and record fixes:** Restores ECH extensions on
  marshal errors, fixes inner ECH padding, omits `pre_shared_key` on outer ECH
  ClientHellos, skips export-only AEAD `0xFFFF`, honors ECH config skip flags,
  and rejects real PSKs with custom ECH. Session resumption validates chains
  even when `dnsName` is empty (honoring `InsecureSkipTimeVerify`), compressed
  certificates reject truncated or trailing bytes, and full handshakes populate
  `cert.Leaf` and `ConnectionState.LocalCertificate`. Key-update, retry-counter,
  and record-read handling prevents alert deadlocks and Go 1.21+ read
  allocations, validates hash availability, ignores unimplemented
  `CurvePreferences` entries, wraps `KeyLogWriter` errors, prefers PKCS#8
  private keys, and keeps RSA key-exchange and 3DES suites disabled with
  server `MinVersion` defaulted to TLS 1.2.

## Releases

Stable releases follow upstream version tags. `Prerelease-Alpha` is the rolling
prerelease; its assets are replaced when a new Alpha version is published.
Runtime versions have a `-slim` suffix. Each target has one build without gVisor.
The build matrix omits Go 1.20 variants for Windows, macOS, and Linux.

Releases include the corresponding source in `custom-core-source.tar.gz` and
Go dependency sources in `vendor.tar.gz` alongside the binaries.

## License

JustClash Core Slim is based on [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo)
and is distributed under the [GNU General Public License, version 3](LICENSE).
This is an unofficial distribution, not an official MetaCubeX release.

- Core and HTTP patches adapt work from Mihomo contributors,
  [Citrus](https://github.com/getmikan/Citrus),
  [Prizrak-Core](https://github.com/legiz-ru/Prizrak-Core),
  [mihomo-proxy-ros](https://github.com/Medium1992/mihomo-proxy-ros),
  [prizrak-http](https://github.com/legiz-ru/prizrak-http),
  [MetaCubeX/http](https://github.com/MetaCubeX/http), and
  [heiher/frp](https://github.com/heiher/frp/blob/ip4p/client/ip4p.go).
- uTLS patches draw on [MetaCubeX/utls](https://github.com/MetaCubeX/utls),
  [refraction-networking/utls](https://github.com/refraction-networking/utls),
  [Prizrak uTLS](https://github.com/legiz-ru/prizrak-utls), and
  [Medium1992/utls](https://github.com/Medium1992/utls).
- Browser references include [bogdanfinn/tls-client](https://github.com/bogdanfinn/tls-client),
  [bogdanfinn/utls](https://github.com/bogdanfinn/utls),
  [curl-impersonate](https://github.com/lexiforest/curl-impersonate),
  [Chrome Root Store](https://chromium.googlesource.com/chromium/src/+/refs/tags/155.0.8059.40/net/data/ssl/chrome_root_store/root_store.textproto),
  and [BoringSSL](https://github.com/google/boringssl/blob/a365138ac60f38b64bfc608b493e0f879845cb88/ssl/handshake_client.c#L530).
- Other references include [Xray-core](https://github.com/XTLS/Xray-core/blob/v26.11.9/core/core.go)
  (and PRs [#7452](https://github.com/XTLS/Xray-core/pull/7452),
  [#7539](https://github.com/XTLS/Xray-core/pull/7539),
  [#7661](https://github.com/XTLS/Xray-core/pull/7661),
  [#7725](https://github.com/XTLS/Xray-core/pull/7725)),
  [Xray REALITY docs](https://github.com/XTLS/Xray-docs-next/blob/main/docs/en/config/transports/reality.md),
  [MetaCubeX/go](https://github.com/MetaCubeX/go), and
  [MetaCubeX LoongArch ABI 1](https://github.com/MetaCubeX/loongarch64-golang).

Those contributions remain the work of their respective authors. Source
references and revisions are retained with the relevant changes in
[`patches/`](patches). This project does not claim sole authorship of
incorporated code or ownership of the original projects, names or trademarks.

The core also includes third-party libraries and other components. Each retains
its applicable license, copyright notices and attribution requirements. The
top-level GPL license does not replace their individual license texts or remove
their notices. Original license and notice files are retained with the
corresponding source, including locally modified dependencies.

Each binary release includes the corresponding core source in
`custom-core-source.tar.gz` and dependency sources in `vendor.tar.gz`.
Modification information is recorded in `DOWNSTREAM.md` within the source
distribution. When redistributing, preserve the applicable licenses, notices
and source availability required by those licenses.

The software is provided without warranty, as described in the applicable
licenses.
