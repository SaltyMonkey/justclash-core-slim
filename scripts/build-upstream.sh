#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: build-upstream.sh [options]

Options:
  --channel <channel>         Release channel: alpha or stable
  --upstream-url <url>        Upstream Git repository URL
  --upstream-ref <ref>       Upstream branch or tag to clone
  --expected-sha <sha>       Verify the cloned commit SHA
  --target-repository <repo> Destination repository in owner/name form
  --git-user-name <name>     Git commit identity name (default: Actions bot)
  --git-user-email <email>   Git commit identity email (default: Actions bot)
  -h, --help                  Show this help
EOF
}

fail() {
  echo "Error: $1" >&2
  echo >&2
  usage >&2
  exit 2
}

github_repository_from_url() {
  local repository="${1%.git}"
  repository="${repository%/}"

  case "$repository" in
    https://github.com/*)
      repository="${repository#https://github.com/}"
      ;;
    http://github.com/*)
      repository="${repository#http://github.com/}"
      ;;
    git@github.com:*)
      repository="${repository#git@github.com:}"
      ;;
    ssh://git@github.com/*)
      repository="${repository#ssh://git@github.com/}"
      ;;
    *)
      return 1
      ;;
  esac

  [[ "$repository" == */* && "$repository" != */*/* ]] || return 1
  printf '%s\n' "$repository"
}

CHANNEL=""
UPSTREAM_URL=""
UPSTREAM_REF=""
EXPECTED_SHA=""
TARGET_REPOSITORY=""
GIT_USER_NAME=""
GIT_USER_EMAIL=""

while (( $# > 0 )); do
  case "$1" in
    --channel)
      (( $# >= 2 )) || fail "--channel requires a value"
      [[ -z "$CHANNEL" ]] || fail "--channel was specified more than once"
      CHANNEL="$2"
      shift 2
      ;;
    --channel=*)
      [[ -z "$CHANNEL" ]] || fail "--channel was specified more than once"
      CHANNEL="${1#*=}"
      shift
      ;;
    --upstream-url)
      (( $# >= 2 )) || fail "--upstream-url requires a value"
      [[ -z "$UPSTREAM_URL" ]] || fail "--upstream-url was specified more than once"
      UPSTREAM_URL="$2"
      shift 2
      ;;
    --upstream-url=*)
      [[ -z "$UPSTREAM_URL" ]] || fail "--upstream-url was specified more than once"
      UPSTREAM_URL="${1#*=}"
      shift
      ;;
    --upstream-ref)
      (( $# >= 2 )) || fail "--upstream-ref requires a value"
      [[ -z "$UPSTREAM_REF" ]] || fail "--upstream-ref was specified more than once"
      UPSTREAM_REF="$2"
      shift 2
      ;;
    --upstream-ref=*)
      [[ -z "$UPSTREAM_REF" ]] || fail "--upstream-ref was specified more than once"
      UPSTREAM_REF="${1#*=}"
      shift
      ;;
    --expected-sha)
      (( $# >= 2 )) || fail "--expected-sha requires a value"
      [[ -z "$EXPECTED_SHA" ]] || fail "--expected-sha was specified more than once"
      EXPECTED_SHA="$2"
      shift 2
      ;;
    --expected-sha=*)
      [[ -z "$EXPECTED_SHA" ]] || fail "--expected-sha was specified more than once"
      EXPECTED_SHA="${1#*=}"
      shift
      ;;
    --target-repository)
      (( $# >= 2 )) || fail "--target-repository requires a value"
      [[ -z "$TARGET_REPOSITORY" ]] || fail "--target-repository was specified more than once"
      TARGET_REPOSITORY="$2"
      shift 2
      ;;
    --target-repository=*)
      [[ -z "$TARGET_REPOSITORY" ]] || fail "--target-repository was specified more than once"
      TARGET_REPOSITORY="${1#*=}"
      shift
      ;;
    --git-user-name)
      (( $# >= 2 )) || fail "--git-user-name requires a value"
      [[ -z "$GIT_USER_NAME" ]] || fail "--git-user-name was specified more than once"
      GIT_USER_NAME="$2"
      shift 2
      ;;
    --git-user-name=*)
      [[ -z "$GIT_USER_NAME" ]] || fail "--git-user-name was specified more than once"
      GIT_USER_NAME="${1#*=}"
      shift
      ;;
    --git-user-email)
      (( $# >= 2 )) || fail "--git-user-email requires a value"
      [[ -z "$GIT_USER_EMAIL" ]] || fail "--git-user-email was specified more than once"
      GIT_USER_EMAIL="$2"
      shift 2
      ;;
    --git-user-email=*)
      [[ -z "$GIT_USER_EMAIL" ]] || fail "--git-user-email was specified more than once"
      GIT_USER_EMAIL="${1#*=}"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      fail "unknown argument: $1"
      ;;
  esac
done

[[ -n "$CHANNEL" ]] || fail "--channel is required"
[[ -n "$UPSTREAM_URL" ]] || fail "--upstream-url is required"
[[ -n "$UPSTREAM_REF" ]] || fail "--upstream-ref is required"
[[ -n "$TARGET_REPOSITORY" ]] || fail "--target-repository is required"

if [[ -z "$GIT_USER_NAME" ]]; then
  GIT_USER_NAME="github-actions[bot]"
fi
if [[ -z "$GIT_USER_EMAIL" ]]; then
  GIT_USER_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"
fi

if [[ "$CHANNEL" != "alpha" && "$CHANNEL" != "stable" ]]; then
  fail "unsupported channel: $CHANNEL"
fi

[[ -n "${GH_TOKEN:-}" ]] || fail "GH_TOKEN environment variable is required"

BUILDER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="$(mktemp -d)"
SOURCE_DIR="$WORK_DIR/source"
DIST_DIR="$WORK_DIR/dist"
RELEASE_DIR="$WORK_DIR/release"

if [[ "$CHANNEL" == "alpha" ]]; then
  BUILD_BRANCH="build/alpha"
  RELEASE_TAG="Prerelease-Alpha"
else
  SAFE_REF="${UPSTREAM_REF//\//-}"
  BUILD_BRANCH="build/stable-${SAFE_REF}"
  VERSION="$UPSTREAM_REF"
  RELEASE_TAG="$UPSTREAM_REF"
fi

cleanup() {
  # The full upstream codebase exists in our repository only while the
  # upstream build workflow is running. Remove the temporary branch afterwards.
  git -C "$SOURCE_DIR" push downstream --delete "$BUILD_BRANCH" >/dev/null 2>&1 || true
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

git clone --depth=1 --branch "$UPSTREAM_REF" \
  "$UPSTREAM_URL" \
  "$SOURCE_DIR"

UPSTREAM_SHA="$(git -C "$SOURCE_DIR" rev-parse HEAD)"

if [[ -n "$EXPECTED_SHA" && "$UPSTREAM_SHA" != "$EXPECTED_SHA" ]]; then
  echo "Upstream ref moved while preparing the build." >&2
  echo "Expected: $EXPECTED_SHA" >&2
  echo "Actual:   $UPSTREAM_SHA" >&2
  exit 3
fi

if [[ "$CHANNEL" == "alpha" ]]; then
  VERSION="alpha-${UPSTREAM_SHA:0:7}"
fi

MODIFIED_AT="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

echo "Channel:      $CHANNEL"
echo "Upstream ref: $UPSTREAM_REF"
echo "Version:      $VERSION"
echo "Build branch: $BUILD_BRANCH"
echo "Release tag:  $RELEASE_TAG"

echo "Applying downstream patches..."
shopt -s nullglob
PATCH_CANDIDATES=("$BUILDER_DIR"/patches/mihomo/*.patch)
if [[ -d "$BUILDER_DIR/patches/mihomo/$CHANNEL" ]]; then
  PATCH_CANDIDATES+=("$BUILDER_DIR"/patches/mihomo/"$CHANNEL"/*.patch)
fi

declare -A SEEN_PATCH_NAMES=()
PATCHES=()
while IFS= read -r -d '' patch; do
  patch_name="$(basename "$patch")"
  if [[ -n "${SEEN_PATCH_NAMES[$patch_name]:-}" ]]; then
    fail "Duplicate patch filename across common and $CHANNEL directories: $patch_name"
  fi
  SEEN_PATCH_NAMES["$patch_name"]=1
  PATCHES+=("$patch")
done < <(
  for patch in "${PATCH_CANDIDATES[@]}"; do
    printf '%s\t%s\0' "$(basename "$patch")" "$patch"
  done | LC_ALL=C sort -z -t $'\t' -k1,1 | cut -z -f2-
)

for patch in "${PATCHES[@]}"; do
  patch_rel="${patch#"$BUILDER_DIR"/patches/}"
  echo "  -> $patch_rel"
  git -C "$SOURCE_DIR" apply --check "$patch"
  git -C "$SOURCE_DIR" apply "$patch"
done

# Core patches may change go.mod, so resolve libraries after applying them.
for patch_dir in "$BUILDER_DIR"/patches/*/; do
  [[ -f "$patch_dir/module" ]] || continue
  command -v go >/dev/null || fail "Go is required for dependency patches"
  module="$(<"$patch_dir/module")"
  module="${module%$'\r'}"
  name="$(basename "$patch_dir")"
  [[ "$name" =~ ^[a-zA-Z0-9_-]+$ ]] || fail "Invalid dependency directory: $name"
  [[ "$module" =~ ^[a-zA-Z0-9][a-zA-Z0-9._~/-]*$ ]] || fail "Invalid module in $name/module"
  LIB_PATCH_CANDIDATES=("$patch_dir"/*.patch)
  if [[ -d "$patch_dir/$CHANNEL" ]]; then
    LIB_PATCH_CANDIDATES+=("$patch_dir/$CHANNEL"/*.patch)
  fi
  (( ${#LIB_PATCH_CANDIDATES[@]} > 0 )) || fail "No dependency patches in $name for $CHANNEL"

  declare -A SEEN_LIB_PATCH_NAMES=()
  LIB_PATCHES=()
  while IFS= read -r -d '' patch; do
    patch_name="$(basename "$patch")"
    if [[ -n "${SEEN_LIB_PATCH_NAMES[$patch_name]:-}" ]]; then
      fail "Duplicate patch filename across $name and $name/$CHANNEL directories: $patch_name"
    fi
    SEEN_LIB_PATCH_NAMES["$patch_name"]=1
    LIB_PATCHES+=("$patch")
  done < <(
    for patch in "${LIB_PATCH_CANDIDATES[@]}"; do
      printf '%s\t%s\0' "$(basename "$patch")" "$patch"
    done | LC_ALL=C sort -z -t $'\t' -k1,1 | cut -z -f2-
  )
  unset SEEN_LIB_PATCH_NAMES

  go -C "$SOURCE_DIR" mod download "$module"
  module_dir="$(cd "$SOURCE_DIR" && go list -m -f '{{.Dir}}' "$module")"
  local_dir=".downstream-deps/$name"
  [[ -d "$module_dir" ]] || fail "Module source unavailable: $module"
  [[ ! -e "$SOURCE_DIR/$local_dir" ]] || fail "Dependency directory already exists: $local_dir"
  mkdir -p "$SOURCE_DIR/.downstream-deps"
  cp -R "$module_dir" "$SOURCE_DIR/$local_dir"
  chmod -R u+w "$SOURCE_DIR/$local_dir"
  for patch in "${LIB_PATCHES[@]}"; do
    patch_rel="${patch#"$BUILDER_DIR"/patches/}"
    echo "  -> $patch_rel"
    git -C "$SOURCE_DIR" apply --directory="$local_dir" --check "$patch"
    git -C "$SOURCE_DIR" apply --directory="$local_dir" "$patch"
  done
  go -C "$SOURCE_DIR" mod edit "-replace=$module=./$local_dir"
done
shopt -u nullglob

cat > "$SOURCE_DIR/DOWNSTREAM.md" <<EOF
# Downstream modification notice

This source tree is an unofficial modified version of MetaCubeX/mihomo.

- Modification date (UTC): ${MODIFIED_AT}
- Upstream ref: ${UPSTREAM_REF}
- Upstream commit: ${UPSTREAM_SHA}
- Downstream runtime version: ${VERSION}-slim

Downstream changes disable EasyTier, Tailscale, and ZeroTier at build time and
exclude TrustTunnel, Hysteria 1, ShadowQUIC, OpenVPN, and ShadowsocksR
implementations using build tags and provide explicit disabled-feature errors.
Inbound implementations are also excluded where those protocols provide them.
The original implementation files remain in the source. Hysteria 2 and ordinary
Shadowsocks and Snell remain available. HTTP /debug endpoints are excluded while
ordinary logging, the REST API, and the UI remain available. Rule bundle (\`BundleMRS.7z\`)
extraction and the \`mihomo yq\` CLI subcommand (where present upstream) are
excluded via build tags (\`no_rule_bundle\`, \`no_yq\`). Every target has a single
build without gVisor; the MIP stack is preserved. These changes append the
\`-slim\` runtime version suffix, disable the core self-update API, and prevent the
temporary upstream workflow from publishing releases or container images.

TUN stack selection accepts only mips and system. Unsupported gvisor/mixed TUN
settings are rejected while decoding configuration; HTTP/SOCKS mixed listeners
remain available.

GET /connections/count returns the active connection count without creating a
full snapshot. WebSocket requests stream the same count with a configurable
interval under the existing API authentication.

Proxy providers skip invalid or build-excluded proxy entries and emit a
warning. Provider override and schema errors remain fatal; updates with no
usable nodes do not replace the previous provider list.

Proxy providers accept one Xray JSON config or an array of configs, optionally
encoded in Base64. Mihomo keeps its own routing rules. A missing or blocking
relay target causes a warning and skips the node. Other relay references are
dropped, so Mihomo connects to the proxy directly.

SOCKS5 supports opt-in resolve-destination for TCP through the existing core DNS
resolver. UDP retains its existing local-resolution behavior, and DNS transports
use the existing bootstrap resolver before entering a local-resolving SOCKS5
outbound.

The downstream resolve-destination option is disabled by default. Destination
lookups use the main DNS resolver rather than the DIRECT or proxy-server DNS
policies; the proxy-server resolver still resolves the SOCKS server itself.

MRS decoding reuses fixed-size buffers and uses synchronous zstd decoding to
reduce temporary allocations. The binary format and loaded rule representation
are unchanged. This adapts upstream PR #3423 at revision
b3c35ab197d8d21328e5f8f77847186de932d6b6, with additional downstream tests.

Rejected configuration reloads with a different fake-IP range preserve active
mappings. WireGuard replacements wait for the previous device to close, including
during overlapping reloads.

Providers refresh overdue caches once at startup without delay, add 0% to 5%
random jitter to scheduled proxy- and rule-provider refresh intervals (including
non-overdue startup waits) and failure backoff delays, and apply backoff after
failed downloads or cache writes. HTTP 401, 404, 410, and 429 keep an exact next
automatic retry deadline at half the provider interval, rounded up to whole
seconds. Other retry delays triple with successive failures and are capped at the
provider interval. Responses exceeding \`size-limit\` are rejected from
Content-Length before reading the body or before parsing or cache replacement.

GeoIP and GeoSite .dat validation accepts custom databases without the CN
category. The updater decodes replacements before saving them, keeps periodic
GEO updates running after startup update errors with half-interval retries on
failures (related to Citrus commit aa29eff), and rejects non-2xx responses on
initial geodata downloads before creating target files. UI archive
downloads verify HTTP 2xx status codes, cap archive size at 48 MiB, and limit
extracted archives to 10,000 entries. HTTP proxies close
the connection after a 407 when the request body remains unread.

MMDB path discovery preserves \`GeoIP.dat\` as the GeoIP DAT filename so GeoIP
DAT verification and updates remain independent of MMDB files (upstream PR
#3275, with downstream tests). GEOSITE rules cache resolved matchers by cache
generation (adapting upstream PR #3433 at revision
2c49f6e76f4cb4df22d1e1115a67feac196f26c3), while removing persistent raw GeoSite
domain caching and capping concurrent cold geodata parses at two reduce startup
and steady-state memory usage.

Configuration milestones and successful controller, inbound, DNS, and TUN starts
are printed at INFO at every log level. The TLS controller loads client CA and
ECH settings before opening its listener. DEBUG formatting is skipped when both
standard output and controller log subscribers filter it out.

Dial-failure health checks probe the failing node first and only refresh that
group's remaining filtered members when it stays dead, sharing the deduplicated
probe controller (20-probe global limit). HealthCheck.proxies is guarded by
hc.mu and snapshotted once per round (upstream PR #3239). Unexpected HTTP
statuses in URLTest return zero delay and an error while marking only that URL
unhealthy (upstream PR #3648), and unified-delay keeps the first HEAD delay when
the second HEAD fails (upstream PR #3623).

/memory reports actual usage from the first message (channel variants live under
\`patches/mihomo/alpha/\` and \`patches/mihomo/stable/\` to stay compatible with
upstream Alpha's \`LocalClient\` commits \`1b9d959\`/\`59d8e46\`). Proxy delay API
requests derive their context from r.Context(), parse timeout as a signed 32-bit
integer (upstream PR #3622), and return 504 only when ctx expired without a
valid delay result (upstream PR #3623). Streaming WebSocket controller
endpoints read client frames after hijack, answer Ping, ignore Pong, acknowledge
Close, serialize writes, and bound control replies and count snapshots to 5
seconds (upstream PR #3624).

DoQ coalesces concurrent cold dials and tracks stream ownership so errors on
retired connections cannot evict replacements (\`patches/mihomo/alpha/0042\` is
rebased onto upstream PR #3741 at 449589c to keep upstream's cancellation
handling intact; \`patches/mihomo/stable/0042\` keeps the \`v1.19.36\` variant).
SOCKS5 ClientHandshake rejects non-zero REP reply codes before reading the
bound address (upstream PR #3673), and SOCKS5 UDP decoding bounds reads to
b[:n]. gRPC (gun) streams derive a per-stream cancelable context and cancel it
on RoundTrip error or Conn.Close() (upstream PR #3212).

XHTTP handles path/query splitting, zero-ended range defaults, Xray defaults for
omitted x-padding-obfs-mode fields on both client and server (upstream PRs #3645
and #3647), numeric/string extra imports, and download XMUX settings.

Share-link conversion normalizes Xray's \`raw\` transport to \`tcp\` across
VLESS, VMess (AEAD URI and legacy base64 JSON), and Trojan, enabling
\`headerType=http\` handling on \`raw\` VLESS and VMess links while keeping
omitted Trojan \`network\` fields unset.

REALITY \`support-x25519mlkem768\` uses \`*bool\` and defaults to true when
omitted in YAML or share links; explicit false still disables X25519MLKEM768 for
legacy servers.

VLESS Vision synchronizes read/write/filter state, coordinates Close with
beginDirect(), and makes listener/sing_vless FrontHeadroom race-free (upstream
PR #3386, Vision commit). Direct switching emits commandPaddingDirect only on
complete inner TLS 1.3 application-data record boundaries (upstream PR #3578,
adapting Xray-core PR #7452), and outer TLS direct reads are wrapped in
directFrameReader to avoid misreading a leading raw 0x15 byte as a TLS alert
(read side of upstream PR #3696).

On Alpha, upstream PR #3725 (fb6f531e28, adapting Xray-core PR #7725) updates
browser User-Agent generators for the two-week Chrome and Firefox release cycles
and fixes MSEdgeUA spacing, and \`patches/mihomo/alpha/0067b\` keeps reusing
them in common/convert/util.go instead of the legacy Chrome 5-70 list (the
original 0067 patch is in \`patches/disabled/\`). REALITY and JLS fallbacks
send browser navigation headers via xhttp.TryDefaultHeadersWith(..., "nav")
instead of bare uTLS labels. On Alpha, upstream PR #3724 (80aa9083e2, adapting
Xray-core PR #7539) drops HTTP/2 ALPS extensions in BuildWebsocketHandshakeState
when WebSocket forces HTTP/1.1 (the original 0064 patch is in
\`patches/disabled/\`). uTLS clients (including REALITY and JLS) set
DynamicRecordSizingDisabled = true (Xray-core PR #7661; handshake timeout and
close_notify handling are unchanged).

This modified source is distributed under GPL-3.0. See \`LICENSE\` for the full
license text. Original copyright and license notices remain in effect.

Patched Go dependencies are included under \`.downstream-deps\` with their
original license files (supporting optional channel subdirectories under
\`patches/<dep>/<channel>/\`). The HTTP/2 request-body send buffer is capped at
32 KiB per sending stream: on stable (\`http v0.1.8\`), patches cover both
\`h2_bundle.go\` and \`http2/transport.go\` and stop closed-connection idle and
health-check timers; on Alpha (\`http v0.2.1\`), patches cover the unified
\`internal/http2/transport.go\` client and stop its health-check timer on exit.
XHTTP HTTP/2 transports coalesce concurrent cold or stalled dials per address
with TCP-progress and backup-dial timers so \`reuse-settings\` \`max-connections\`
bounds underlying sockets as well as HTTP transports, and set \`request.GetBody\`
on \`packet-up\` bodies for H2 \`REFUSED_STREAM\` retries. uTLS uses one Chrome
155-based ClientHello for IDs 155 through 159, with \`HelloChrome_159\`
as the default. It advertises \`trust_anchors\`. \`HelloEdge_157\` and
\`HelloEdge_158\` use that Chrome spec with \`trust_anchors\` removed, with
\`HelloEdge_158\` as the default.
Firefox IDs 156, 160, 161, and 162 share one profile with a uniformly random
GREASE ECH encapsulated key, and \`HelloFirefox_162\` is the default.
\`HelloIOS_26\` uses the existing \`HelloSafari_26_3\` preset. The \`random\` uTLS
fingerprint pool selects Chrome (65%), Safari (20%), Edge (10%), or Firefox (5%).
uTLS keeps the private keys for secondary classical shares, shuffles movable Chrome TLS
extensions uniformly via \`crypto/rand\`, and incorporates targeted uTLS fixes
and Go 1.26/1.27 stdlib cleanups for ECH error restoration/PSK/padding/skip
handling, empty-dnsName session chain checks with \`InsecureSkipTimeVerify\`,
compressed certificate trailing-byte validation, \`handleKeyUpdate\` locking and
\`retryCount\` resets, \`X509KeyPair\` \`cert.Leaf\`,
\`ConnectionState.LocalCertificate\`, Go 1.21+ allocation-free \`readAtLeast\`
record buffering, \`verifyHandshakeSignature\` hash availability,
\`supportsCurve\` filtering of unimplemented \`CurvePreferences\`,
\`KeyLogWriter\` error wrapping, PKCS#8-first \`parsePrivateKey\`, disabled
RSA-kex/3DES cipher suites (retaining \`TLS_RSA_WITH_AES_128_CBC_SHA256\`), and
TLS 1.2 default server \`MinVersion\`.
The initial profile comparisons used bogdanfinn/tls-client and bogdanfinn/utls.

Default builds use MetaCubeX Go 1.27. Chrome and Edge advertise their ML-DSA
signature scheme IDs on all supported Go versions, while standard TLS connections
gate ML-DSA in both \`signature_algorithms\` and \`signature_algorithms_cert\` on
TLS 1.3 \`MaxVersion\`. Client and \`utls.Server\` TLS 1.3 handshakes with ML-DSA
authentication require Go 1.27 or later and explicitly reject ML-DSA server/mTLS
certificates and \`ServerKeyExchange\` schemes below TLS 1.3; \`generate_cert.go\`
adds \`--mldsa\`. The Firefox profile advertises ECDSA and RSA signature
schemes.
EOF

git -C "$SOURCE_DIR" add -A

# The downstream repository does not contain the shallow upstream commit. Build
# a self-contained root commit so the temporary branch never references objects
# that exist only in the upstream repository.
SOURCE_TREE_SHA="$(git -C "$SOURCE_DIR" write-tree)"
PATCHED_SHA="$(
  printf 'Downstream build changes for %s %s\n' "$CHANNEL" "$VERSION" \
    | git -C "$SOURCE_DIR" \
        -c "user.name=$GIT_USER_NAME" \
        -c "user.email=$GIT_USER_EMAIL" \
        commit-tree "$SOURCE_TREE_SHA"
)"

git -C "$SOURCE_DIR" remote add downstream \
  "https://x-access-token:${GH_TOKEN}@github.com/${TARGET_REPOSITORY}.git"

# A temporary ref is required because actions/checkout in the original workflow
# must see the upstream source tree and its patched build.yml.
git -C "$SOURCE_DIR" push --force downstream \
  "${PATCHED_SHA}:refs/heads/${BUILD_BRANCH}"

OLD_RUN_ID="$(
  gh run list \
    --repo "$TARGET_REPOSITORY" \
    --workflow build.yml \
    --branch "$BUILD_BRANCH" \
    --event workflow_dispatch \
    --limit 1 \
    --json databaseId \
    --jq '.[0].databaseId // empty'
)"

echo "Dispatching upstream build workflow..."
gh workflow run build.yml \
  --repo "$TARGET_REPOSITORY" \
  --ref "$BUILD_BRANCH" \
  -f "version=$VERSION"

RUN_ID=""
for _ in $(seq 1 60); do
  CANDIDATE="$(
    gh run list \
      --repo "$TARGET_REPOSITORY" \
      --workflow build.yml \
      --branch "$BUILD_BRANCH" \
      --event workflow_dispatch \
      --limit 1 \
      --json databaseId \
      --jq '.[0].databaseId // empty'
  )"

  if [[ -n "$CANDIDATE" && "$CANDIDATE" != "$OLD_RUN_ID" ]]; then
    RUN_ID="$CANDIDATE"
    break
  fi

  sleep 2
done

if [[ -z "$RUN_ID" ]]; then
  echo "Unable to locate the dispatched build workflow run." >&2
  exit 4
fi

echo "Build run: $RUN_ID"
gh run watch "$RUN_ID" \
  --repo "$TARGET_REPOSITORY" \
  --exit-status

mkdir -p "$DIST_DIR" "$RELEASE_DIR"

gh run download "$RUN_ID" \
  --repo "$TARGET_REPOSITORY" \
  --dir "$DIST_DIR"

# Publish binary archives, the vendored Go source, and a corresponding-source
# snapshot. Distro packages and toolchains remain workflow artifacts.
while IFS= read -r -d '' file; do
  base="$(basename "$file")"
  cp "$file" "$RELEASE_DIR/$base"
done < <(
  find "$DIST_DIR" -type f \
    \( -name 'mihomo*.gz' -o -name 'mihomo*.zip' \) \
    -print0
)

VENDOR_ARCHIVE="$(find "$DIST_DIR" -type f -name vendor.tar.gz -print -quit)"
if [[ -z "$VENDOR_ARCHIVE" ]]; then
  echo "The upstream build did not produce vendor.tar.gz." >&2
  exit 5
fi

SOURCE_SNAPSHOT_DIR="$WORK_DIR/source-snapshot/source"
mkdir -p "$SOURCE_SNAPSHOT_DIR"
git -C "$SOURCE_DIR" archive "$PATCHED_SHA" \
  | tar -x -C "$SOURCE_SNAPSHOT_DIR"
tar -xzf "$VENDOR_ARCHIVE" -C "$SOURCE_SNAPSHOT_DIR"
tar -C "$WORK_DIR/source-snapshot" \
  -czf "$RELEASE_DIR/custom-core-source.tar.gz" \
  source

cp "$VENDOR_ARCHIVE" "$RELEASE_DIR/vendor.tar.gz"
cp "$SOURCE_DIR/LICENSE" "$RELEASE_DIR/LICENSE"
printf '%s\n' "$VERSION" > "$RELEASE_DIR/version.txt"

if ! find "$RELEASE_DIR" -maxdepth 1 -type f -name 'mihomo-*' | grep -q .; then
  echo "No binary archives were downloaded from the upstream build." >&2
  exit 5
fi

(
  cd "$RELEASE_DIR"
  find . -maxdepth 1 -type f ! -name checksums.txt ! -name version.txt -printf '%P\n' \
    | sort \
    | xargs sha256sum > checksums.txt
)

NOTES="$WORK_DIR/release-notes.txt"
UPSTREAM_RELEASE_NOTES=""
UPSTREAM_RELEASE_SHA=""
UPSTREAM_REPOSITORY=""
UPSTREAM_WEB_URL="${UPSTREAM_URL%.git}"

if UPSTREAM_REPOSITORY="$(github_repository_from_url "$UPSTREAM_URL")"; then
  UPSTREAM_WEB_URL="https://github.com/${UPSTREAM_REPOSITORY}"
  UPSTREAM_RELEASE_REFS=""

  if UPSTREAM_RELEASE_REFS="$(
    git ls-remote "$UPSTREAM_URL" \
      "refs/tags/${RELEASE_TAG}" \
      "refs/tags/${RELEASE_TAG}^{}" 2>/dev/null
  )"; then
    UPSTREAM_RELEASE_SHA="$(
      printf '%s\n' "$UPSTREAM_RELEASE_REFS" \
        | awk \
            -v direct="refs/tags/${RELEASE_TAG}" \
            -v peeled="refs/tags/${RELEASE_TAG}^{}" \
            '$2 == direct { direct_sha = $1 }
             $2 == peeled { peeled_sha = $1 }
             END { print peeled_sha != "" ? peeled_sha : direct_sha }'
    )"
  fi

  if [[ "$UPSTREAM_RELEASE_SHA" == "$UPSTREAM_SHA" ]]; then
    if ! UPSTREAM_RELEASE_NOTES="$(
      gh api "repos/${UPSTREAM_REPOSITORY}/releases/tags/${RELEASE_TAG}" \
        --jq '.body // empty' 2>/dev/null
    )"; then
      echo "Warning: unable to fetch original upstream release notes." >&2
      UPSTREAM_RELEASE_NOTES=""
    fi
  elif [[ -n "$UPSTREAM_RELEASE_SHA" ]]; then
    echo "Warning: upstream release tag does not match the cloned commit; original release notes are omitted." >&2
  else
    echo "Warning: upstream release tag was not found; original release notes are omitted." >&2
  fi
else
  echo "Warning: cannot derive a GitHub repository from --upstream-url; original release notes are omitted." >&2
fi

{
  echo "## Slim build"
  echo
  echo "Unofficial downstream build based on MetaCubeX/mihomo."
  echo
  if [[ "$UPSTREAM_WEB_URL" == http://* || "$UPSTREAM_WEB_URL" == https://* ]]; then
    printf -- '- Upstream source: [MetaCubeX/mihomo](%s)\n' "$UPSTREAM_WEB_URL"
    printf -- '- Upstream commit: [%s](%s/commit/%s)\n' \
      "$UPSTREAM_SHA" "$UPSTREAM_WEB_URL" "$UPSTREAM_SHA"
  else
    echo "- Upstream source: $UPSTREAM_URL"
    echo "- Upstream commit: $UPSTREAM_SHA"
  fi
  echo "- Runtime version: ${VERSION}-slim"
  echo
  echo "### Downstream changes"
  echo
  echo "- EasyTier, Tailscale, and ZeroTier are excluded at build time."
  echo "- TrustTunnel, Hysteria 1, ShadowQUIC, OpenVPN, and ShadowsocksR are disabled, including their inbounds where provided."
  echo "- Hysteria 2, ordinary Shadowsocks, Snell, and static TCP/UDP tunnels remain available."
  echo "- HTTP /debug endpoints (pprof, vars, and manual GC) are excluded; ordinary logging, the API, and UI remain available."
  echo "- Rule bundle (\`BundleMRS.7z\`) extraction is excluded (\`no_rule_bundle\`), falling back to regular rule-provider sources; on Alpha, the \`mihomo yq\` CLI subcommand is also excluded (\`no_yq\`)."
  echo "- All targets are built without gVisor; the MIP stack remains available."
  echo "- TUN accepts mips (default) and system; gvisor/mixed are removed from the TUN stack mapping. HTTP/SOCKS mixed listeners remain available."
  echo "- Core self-update is disabled; UI and GEO database updates remain available."
  echo "- HTTP and WebSocket \`/connections/count\` provide the active connection count without full snapshots."
  echo "- SOCKS5 supports optional \`resolve-destination: true\` through the existing core DNS resolver."
  echo "- Proxy providers skip invalid or build-disabled proxy entries with a warning; provider override and schema errors remain fatal and empty updates preserve the previous list."
  echo "- Proxy providers import Xray JSON configs individually or in arrays, with optional Base64 encoding. Nodes with missing or blocking relay targets are skipped with a warning. Other nodes connect without the relay."
  echo "- MRS loading reuses binary-reader buffers and uses synchronous zstd decoding to reduce temporary allocations (upstream PR #3423, with downstream tests)."
  echo "- Overdue provider refreshes run once at startup, while scheduled proxy- and rule-provider refreshes and backoff retries add 0% to 5% random jitter. HTTP 401, 404, 410, and 429 keep an exact automatic retry deadline at half the configured interval, rounded up to whole seconds; other retry delays triple up to the interval."
  echo "- Provider downloads that exceed \`size-limit\` are rejected from Content-Length before reading the body or before parsing, preserving the previous cache."
  echo "- GeoIP and GeoSite .dat validation accepts custom databases without the CN category and decodes updates before saving them."
  echo "- MMDB path discovery preserves \`GeoIP.dat\` as the GeoIP DAT filename (upstream PR #3275, with downstream tests)."
  echo "- GEOSITE rules cache resolved matchers by cache generation to avoid repeated global lookups and allocations across reloads (upstream PR #3433)."
  echo "- Raw GeoSite category domain slices are not kept after matcher compilation, and concurrent cold geodata parses are capped at 2."
  echo "- HTTP proxies close the connection after a 407 when the request body remains unread."
  echo "- Configuration milestones and successful controller, inbound, DNS, and TUN starts stay visible at INFO even with \`log-level: error\` or \`log-level: silent\`. DEBUG formatting is skipped when neither standard output nor log subscribers request it."
  echo "- Rejected reloads with a different fake-IP range preserve active mappings. WireGuard replacement waits for the previous device to close."
  echo "- Dial-failure health checks probe the failing node first and only refresh that group's remaining filtered members when it stays dead, sharing the deduplicated probe controller (20-probe global limit). \`HealthCheck.proxies\` is guarded by \`hc.mu\` and snapshotted once per round (upstream PR #3239)."
  echo "- \`URLTest\` reports unexpected HTTP statuses with zero delay and an error for that URL (upstream PR #3648), and \`unified-delay\` preserves the first HEAD delay when the second HEAD fails (upstream PR #3623)."
  echo "- \`/memory\` reports actual usage from the first message (\`alpha/0016\` and \`alpha/0045\` are rebased onto upstream Alpha's \`LocalClient\` commits \`1b9d959\`/\`59d8e46\`; \`stable/\` keeps the \`v1.19.36\` variants). Proxy delay API requests cancel on disconnect, parse \`timeout\` as int32 (upstream PR #3622), and return \`504\` only when \`ctx\` expired without a valid delay result (upstream PR #3623). Streaming WebSocket endpoints handle client \`Ping\`/\`Pong\`/\`Close\` frames with 5-second control/snapshot bounds (upstream PR #3624)."
  echo "- DoQ coalesces concurrent cold dials and tracks stream ownership (\`alpha/0042\` is rebased onto upstream PR #3741 to keep upstream's cancellation handling intact). SOCKS5 \`ClientHandshake\` rejects non-zero \`REP\` reply codes (upstream PR #3673), and SOCKS5 UDP decoding bounds reads to \`b[:n]\`. gRPC (\`gun\`) streams cancel per-stream contexts on \`RoundTrip\` error or \`Conn.Close()\` (upstream PR #3212)."
  echo "- Sniffer skip caching ignores zero-byte EOF/closed pre-connects before initial payload bytes arrive."
  echo "- UI archive downloads require HTTP 2xx status codes, enforce a 48 MiB archive limit, and limit extraction to 10,000 entries."
  echo "- The periodic GEO updater keeps running after failed startup checks/updates (retrying after half the interval on failures), and initial geodata downloads verify HTTP 2xx status codes before creating the target file."
  echo "- XHTTP applies path/query splitting, zero-ended range defaults, Xray defaults for omitted \`x-padding-obfs-mode\` fields on both client and server (upstream PRs #3645 and #3647), numeric/string extra imports, and download XMUX settings."
  echo "- XHTTP HTTP/2 transports coalesce concurrent cold or stalled dials per address with TCP-progress and backup-dial timers so \`reuse-settings\` \`max-connections\` bounds underlying sockets as well as HTTP transports, and set \`request.GetBody\` on \`packet-up\` bodies for H2 \`REFUSED_STREAM\` retries."
  echo "- HTTP/2 send scratch buffers are capped at 32 KiB per stream and closed-connection timers are stopped (\`http v0.1.8\` \`h2_bundle.go\` + \`http2/transport.go\` on stable; unified \`internal/http2/transport.go\` health-check timer on Alpha)."
  echo "- On Alpha, upstream PR #3725 (Xray-core PR #7725) provides the two-week Chrome and Firefox User-Agent cycles and \`MSEdgeUA\` spacing fix, and \`alpha/0067b\` reuses them in \`common/convert/util.go\` instead of the legacy Chrome 5-70 list (\`0067\` is in \`patches/disabled/\`). REALITY and JLS fallbacks send browser navigation headers instead of bare uTLS labels."
  echo "- On Alpha, upstream PR #3724 (Xray-core PR #7539) drops HTTP/2 ALPS extensions when WebSocket forces HTTP/1.1 (\`0064\` is in \`patches/disabled/\`). uTLS clients (including REALITY and JLS) set \`DynamicRecordSizingDisabled = true\` (Xray-core PR #7661; handshake timeout and \`close_notify\` handling are unchanged)."
  echo "- REALITY \`support-x25519mlkem768\` uses \`*bool\` and defaults to \`true\` when omitted in YAML or share links; explicit \`false\` still disables it for legacy servers."
  echo "- VLESS Vision synchronizes read/write/filter state, coordinates \`Close\` with \`beginDirect()\`, and keeps \`listener/sing_vless\` \`FrontHeadroom\` race-free (upstream PR #3386, Vision commit), switches to direct copy only on complete inner TLS 1.3 application-data record boundaries (upstream PR #3578 / Xray-core PR #7452), and guards outer TLS direct reads against a leading raw \`0x15\` byte (read side of upstream PR #3696)."
  echo "- Share-link conversion normalizes Xray's \`raw\` transport to \`tcp\` across VLESS, VMess (AEAD URI and legacy base64 JSON), and Trojan, enabling \`headerType=http\` handling on \`raw\` VLESS and VMess links while keeping omitted Trojan \`network\` fields unset."
  echo "- Default uTLS profiles select Chrome 159 (shared Chrome 155-based spec), Edge 158 (shared with Edge 157, Chrome spec with \`trust_anchors\` removed), Firefox 162 (shared with Firefox 156, 160, and 161), and iOS 26 (Safari 26.3 preset); the \`random\` fingerprint pool selects Chrome (65%), Safari (20%), Edge (10%), or Firefox (5%). uTLS keeps the private keys for secondary classical shares, uniformly shuffles movable Chrome extensions, and includes targeted fixes and Go 1.26/1.27 stdlib cleanups for ECH error/PSK/padding/skip handling, resumption chain verification (\`InsecureSkipTimeVerify\` and empty \`dnsName\`), compressed certificate validation, \`handleKeyUpdate\`/\`retryCount\`, \`X509KeyPair\` \`cert.Leaf\`, \`ConnectionState.LocalCertificate\`, allocation-free Go 1.21+ \`readAtLeast\`, \`verifyHandshakeSignature\` hash availability, \`supportsCurve\`, \`KeyLogWriter\` error wrapping, PKCS#8-first \`parsePrivateKey\`, disabled RSA-kex/3DES cipher suites (retaining \`TLS_RSA_WITH_AES_128_CBC_SHA256\`), and TLS 1.2 default server \`MinVersion\`."
  echo "- Default builds use MetaCubeX Go 1.27. Chrome and Edge advertise ML-DSA on all supported Go versions, while standard TLS connections gate ML-DSA in both \`signature_algorithms\` and \`signature_algorithms_cert\` on TLS 1.3 \`MaxVersion\`. Client and \`utls.Server\` TLS 1.3 handshakes with ML-DSA authentication require Go 1.27 or later and explicitly reject ML-DSA server/mTLS certificates and \`ServerKeyExchange\` schemes below TLS 1.3; \`generate_cert.go\` adds \`--mldsa\`."
  echo "- The runtime version carries the \`-slim\` suffix."
  echo
  echo "### Build profile"
  echo
  echo "- Single build without gVisor: \`no_easytier,no_tailscale,no_zerotier,no_trusttunnel,no_hysteria1,no_shadowquic,no_openvpn,no_shadowsocksr,no_debug_http,no_rule_bundle,no_yq\`"
  echo
  echo "### Source and dependencies"
  echo
  echo "- \`custom-core-source.tar.gz\` contains the corresponding patched source and vendored Go dependencies."
  echo "- \`vendor.tar.gz\` contains the vendored Go dependencies separately."

  if [[ -n "$UPSTREAM_RELEASE_NOTES" ]]; then
    echo
    echo "---"
    echo
    echo "## Original upstream release notes"
    echo
    echo "> These notes describe the original upstream release. EasyTier, Tailscale, ZeroTier, TrustTunnel, Hysteria 1, ShadowQUIC, OpenVPN, and ShadowsocksR are disabled in this Slim build."
    echo
    printf '%s\n' "$UPSTREAM_RELEASE_NOTES"
  fi
} > "$NOTES"

# The release tags point to the builder repository, not to a permanent mirror of
# the upstream codebase. Corresponding patched source is kept as a release asset.
BUILDER_SHA="$(git -C "$BUILDER_DIR" rev-parse HEAD)"

if gh release view "$RELEASE_TAG" \
    --repo "$TARGET_REPOSITORY" >/dev/null 2>&1; then

  echo "Replacing assets in existing release $RELEASE_TAG"

  mapfile -t OLD_ASSETS < <(
    gh release view "$RELEASE_TAG" \
      --repo "$TARGET_REPOSITORY" \
      --json assets \
      --jq '.assets[].name'
  )

  for asset in "${OLD_ASSETS[@]}"; do
    [[ -n "$asset" ]] || continue
    gh release delete-asset "$RELEASE_TAG" "$asset" \
      --repo "$TARGET_REPOSITORY" \
      --yes
  done

  gh release upload "$RELEASE_TAG" "$RELEASE_DIR"/* \
    --repo "$TARGET_REPOSITORY"

  if [[ "$CHANNEL" == "alpha" ]]; then
    gh release edit "$RELEASE_TAG" \
      --repo "$TARGET_REPOSITORY" \
      --title "$RELEASE_TAG" \
      --notes-file "$NOTES" \
      --prerelease
  else
    gh release edit "$RELEASE_TAG" \
      --repo "$TARGET_REPOSITORY" \
      --title "$RELEASE_TAG" \
      --notes-file "$NOTES"
  fi

else
  if [[ "$CHANNEL" == "alpha" ]]; then
    gh release create "$RELEASE_TAG" "$RELEASE_DIR"/* \
      --repo "$TARGET_REPOSITORY" \
      --target "$BUILDER_SHA" \
      --title "$RELEASE_TAG" \
      --notes-file "$NOTES" \
      --prerelease
  else
    gh release create "$RELEASE_TAG" "$RELEASE_DIR"/* \
      --repo "$TARGET_REPOSITORY" \
      --target "$BUILDER_SHA" \
      --title "$RELEASE_TAG" \
      --notes-file "$NOTES"
  fi
fi

echo "Published $RELEASE_TAG"
