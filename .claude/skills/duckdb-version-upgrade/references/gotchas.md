# Build-environment gotchas

Build fixes specific to this machine (macOS behind a Netskope SSL-intercepting proxy, ~1 MB/s).
Each entry: **symptom → cause → fix → verified-on-version**. New entries are added only as a
proposed diff **after a green build** (never auto-appended mid-run), tagged with version + date.

---

## 1. Cargo can't find the cert bundle / TLS failures on crate downloads

- **Symptom:** cargo fails fetching crates; `~/.cargo/config.toml` points `[http] cainfo` at
  `/tmp/combined-certs.pem`, which is missing.
- **Cause:** `/tmp` is cleared on reboot, so the combined bundle disappears.
- **Fix:** rebuild it (system certs + Netskope CAs), then pass it to the build:
  ```bash
  cat /etc/ssl/cert.pem \
      "/Library/Application Support/Netskope/STAgent/download/nscacert.pem" \
      "/Library/Application Support/Netskope/STAgent/download/nstenantcert.pem" \
      > /tmp/combined-certs.pem
  ```
  Build env: `CARGO_HTTP_CAINFO`, `SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE` all = `/tmp/combined-certs.pem`.
- **verified-on-version:** v1.5.4 (2026-07-02)

## 2. Cargo download timeout on a large crate (`aws-lc-sys`)

- **Symptom:** `warning: spurious network error ... Timeout was reached (failed to download any
  data for aws-lc-sys ... within 30s)`, then `error: failed to download`.
- **Cause:** cargo downloads crates in parallel and saturates the ~1 MB/s proxy; `aws-lc-sys`
  (~9.5 MB, pulled in by delta's rustls TLS backend) can't get any data within the default 30s
  low-speed window.
- **Fix:** raise the timeout, add retries, and serialize downloads:
  `CARGO_HTTP_TIMEOUT=300 CARGO_NET_RETRY=10 CARGO_HTTP_MULTIPLEXING=false`.
- **verified-on-version:** v1.5.4 (2026-07-02)

## 3. delta `acceptance/build.rs` cert failure (`InvalidCertificate(UnknownIssuer)`)

- **Symptom:** delta_kernel build dies ~73% in; sub-log shows
  `panicked at acceptance/build.rs: ... Io(InvalidCertificate(UnknownIssuer))`.
- **Cause:** the `acceptance` crate's `build.rs` downloads Delta Acceptance Test (DAT) data from
  GitHub over `ureq`/rustls, which trusts only Mozilla roots and rejects the Netskope MITM CA.
  The cargo cainfo fix does NOT help (different HTTP client). The crate is only built because the
  delta pin enables the `test-ffi` feature.
- **Fix:** the build script skips both downloads if `.done` markers exist; the crate compiles
  fine without the test data (only `#[test]` code uses it):
  ```bash
  ACC=build/release/rust/src/delta_kernel/acceptance
  mkdir -p "$ACC/tests/dat" "$ACC/workloads"
  printf 'done' > "$ACC/tests/dat/.done"
  printf 'done' > "$ACC/workloads/.done"
  ```
- **ORDERING:** `make clean` wipes `build/`, and the delta source is only populated after CMake
  configure runs. So create the markers **after configure repopulates the delta FetchContent
  source** (i.e. after the build has started and reached/failed the delta step), then resume the
  build. Creating them before `make clean` or before configure is a no-op.
- **verified-on-version:** v1.5.4 (2026-07-02)

## 4. Harmless `ld` macOS-SDK version warnings

- **Symptom:** many `ld: warning: object file (... libdelta_kernel_ffi.a ...) was built for newer
  'macOS' version (15.0) than being linked (13.3)`.
- **Cause:** Rust's `compiler_builtins` objects target the macOS 15 SDK; linked against a 13.3
  deployment target.
- **Fix:** none needed — warnings only, build succeeds. Do not chase these.
- **verified-on-version:** v1.5.4 (2026-07-02)

---

## Full working recipe (from scratch)

```bash
# 1. cert bundle
cat /etc/ssl/cert.pem "/Library/Application Support/Netskope/STAgent/download/nscacert.pem" \
    "/Library/Application Support/Netskope/STAgent/download/nstenantcert.pem" > /tmp/combined-certs.pem

# 2. clean (required on version change) + build with cargo network env
make clean
CARGO_HTTP_TIMEOUT=300 CARGO_NET_RETRY=10 CARGO_HTTP_MULTIPLEXING=false \
CARGO_HTTP_CAINFO=/tmp/combined-certs.pem SSL_CERT_FILE=/tmp/combined-certs.pem \
REQUESTS_CA_BUNDLE=/tmp/combined-certs.pem make release

# 3. when it fails at the acceptance step, create the .done markers (paths above) and re-run the
#    same make release command — cached crates + compiled duckdb resume; only the tail rebuilds.
```

Notes:
- `ninja` is not installed locally; `make release` falls back to the Make generator (slower, fine).
- Use `set -o pipefail` if piping `make` through `tee`, else the pipeline masks make's exit code.
- Read the real Rust error from `build/release/rust/src/delta_kernel-stamp/delta_kernel-build-err.log`,
  not the top-level `make` error.
