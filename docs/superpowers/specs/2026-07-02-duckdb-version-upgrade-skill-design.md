# Design: `duckdb-version-upgrade` skill

**Date:** 2026-07-02
**Status:** Approved design (pre-implementation)
**Goal:** Encode the full DuckDB-version upgrade workflow for this Unity Catalog extension
fork as a reusable Claude Code skill, so future upgrades cost minutes of decisions instead
of 3–4 hours of rediscovery.

## Problem

Upgrading the fork to a new DuckDB release (just done: v1.5.0 → v1.5.4) required rediscovering,
each time: how the submodule/delta versions relate, a set of build-environment gotchas behind
a corporate proxy, which fork enhancements still need porting vs. have been upstreamed, and how
to verify against live Databricks. The knowledge exists but is not operationalized.

## Non-goals

- Making the build faster. The Rust `delta-kernel` + `aws-lc-sys` compile over a ~1 MB/s
  proxy is the largest time chunk and is **irreducible**. The skill saves *rediscovery* time,
  not *compile* time.
- Fully autonomous upgrades. The skill checkpoints between phases for human go-ahead.
- Auto-rewriting docs/tests. Doc drift is *reported*, not silently rewritten.

## Key decisions (locked)

1. **Autonomy:** checkpoint at each phase — run a phase, show results, get go-ahead.
2. **Adaptivity:** a diagnostic playbook for build failures; learnings are proposed as diffs to
   the knowledge files **after a green build** (not mid-run), version+date tagged.
3. **Verification:** offline load/registration smoke test always; a **live Databricks query is
   the recommended real proof** (env-var token; skips cleanly if absent).
4. **Fork porting:** curated manifest reconciled against a `git merge-base` diff (ground truth):
   port needed / skip upstreamed / drop obsolete.
5. **Location:** commit `.claude/skills/duckdb-version-upgrade/` to the repo (reproducible on
   fresh clones); keep `.claude/settings*.json` gitignored (contains a real token + local perms).
6. **Knowledge store:** the skill's `references/` are the single canonical source, seeded from
   the current memory files; memory files slim to pointers. No parallel/drifting store.

## Layout

```
.claude/skills/duckdb-version-upgrade/
├── SKILL.md                    # stable: phased workflow, version-set DERIVATION method, diagnostic playbook
└── references/
    ├── gotchas.md              # build-environment fixes; grows via propose-diff-on-success
    └── fork-manifest.md        # fork enhancements: what/why/where/status-per-version
```

`.gitignore` (targeted): ignore `.claude/settings.json` and `.claude/settings.local.json`;
allow `.claude/skills/`.

## Phases (each ends at a checkpoint)

### Phase 0 — Preconditions (new, from review)
- Working tree clean/committed (or explicit stash); record **baseline commit** for rollback.
- Confirm starting branch; create/checkout the target version branch.
- Cheap probes (fail fast, before any long build):
  - cert bundle `/tmp/combined-certs.pem` exists; Netskope source cert paths still valid.
  - target `extension-ci-tools` **branch** exists (`git ls-remote`) — per-version *branches*, not tags.
  - target `duckdb-delta` **codename branch** exists and resolve its tip to a commit SHA.
- Output: resolved version set + baseline commit. → checkpoint.

### Phase 1 — Discover version set
- Resolve the trio for the target DuckDB version:
  - **duckdb core**: numbered tag `vX.Y.Z` (`git ls-remote --tags`).
  - **extension-ci-tools**: per-version *branch* `vX.Y.Z` (asymmetry #1).
  - **duckdb-delta**: **codename branch** (e.g. `v1.5-variegata`) — NO numbered tags (asymmetry #2).
    The mapping tag→codename must be *derived*, not looked up in a stale table. SKILL.md documents
    the derivation method (inspect duckdb-delta branches, match the DuckDB minor line / its pinned
    duckdb submodule). → checkpoint: confirm target.

### Phase 2 — Bump submodules + delta pin
- `git -C duckdb checkout <tag>`; `git -C extension-ci-tools checkout <branch>`; then
  `git add duckdb extension-ci-tools`. **NEVER `git submodule update`** — it reverts to the
  superproject-recorded gitlink.
- Set delta `GIT_TAG` in `extension_config.cmake` to the resolved codename-tip **commit SHA**
  (reproducible pin, not a moving branch ref). → checkpoint.

### Phase 3 — Build (preemptive gotchas + diagnostic playbook)
- Apply known gotchas as **preconditions/setup**, respecting ordering:
  1. Rebuild `/tmp/combined-certs.pem` = system certs + Netskope CAs (if cargo config references it).
  2. `make clean` (required on version change — stale FetchContent/CMake cache conflicts).
  3. `make release` with `CARGO_HTTP_TIMEOUT=300 CARGO_NET_RETRY=10 CARGO_HTTP_MULTIPLEXING=false`
     and `CARGO_HTTP_CAINFO/SSL_CERT_FILE/REQUESTS_CA_BUNDLE=/tmp/combined-certs.pem`.
  4. **After configure repopulates the delta FetchContent source**, create the acceptance
     `.done` markers (`.../delta_kernel/acceptance/tests/dat/.done` and `.../workloads/.done`).
     ORDERING: `make clean` wipes `build/`, so markers must be (re)created after configure, then
     resume the build. Encode this dependency.
- **Diagnostic playbook** on failure:
  1. The top-level `make` error is never the cause — read the real sub-log
     (e.g. `build/release/rust/src/delta_kernel-stamp/*-err.log`).
  2. Classify: network/cert · build-script download · API/version mismatch · genuine code break.
  3. Fix minimally; resume (no `make clean` unless the version changed).
  4. Stage the symptom→cause→fix for a propose-diff to `gotchas.md` on success.
- → checkpoint: build green (note harmless `ld` macOS-SDK warnings are expected).

### Phase 4 — Port fork enhancements
- Ground truth: `git diff <merge-base(old,new)> <fork-branch>` — the complete fork delta.
- Reconcile each item against `fork-manifest.md`:
  - **needed** → port (adapting to new upstream shapes, e.g. v1.5.4's properties map);
  - **upstreamed** → skip, and *verify* it's upstreamed (grep the new duckdb source) before skipping;
  - **obsolete** → drop + note.
- **Signature-drift branch (new, from review):** if a port no longer applies or fails to compile
  because a DuckDB internal changed (`SecretManager`, `AccessMode`, `LogicalType`, the properties
  map, etc.), stop and reconcile the hunk with the human — do not force it.
- Rebuild incrementally to confirm green. → checkpoint: review diffs.

### Phase 5 — Verify
- **Offline (always):** load UC + delta into the new binary; assert `unity_catalog`/`delta`
  loaded and `unity_catalog`/`uc` secret types register.
- **Live (recommended real proof):** if `DATABRICKS_TOKEN` (+ endpoint/region) is in the
  environment, `CREATE SECRET`, `ATTACH`, and run a filtered `SELECT` against a real table.
  This is the verification that actually catches credential/scan regressions (the offline test
  would NOT have caught the READ_WRITE-vs-READ 403). Skip cleanly if no token.
- **Secrets hygiene:** env-var only; never inline in SQL/command, never echo, never persist to a
  reference file. → checkpoint.

### Phase 6 — Commit + reports
- Stage the logical change set (submodule bumps + delta pin + ported source); structured commit
  message; commit only on confirm; push only if asked.
- **Doc-drift report (required):** flag any repo docs/instructions (CLAUDE.md, README, project
  instructions) that still describe an obsolete workflow (e.g. re-applying the now-upstreamed
  variant patch). Report even if not rewriting.
- **Propose knowledge diffs:** emit version+date-tagged diffs to `gotchas.md` / `fork-manifest.md`
  for any new gotcha or upstreamed-status change discovered this run; apply on approval.
- **Rollback path:** if aborting a half-done upgrade, restore the baseline commit and
  `git submodule update` (the one legitimate use of its reverting behavior).

## Knowledge files (seeded from this session)

**`gotchas.md`** — each entry: symptom → cause → fix → verified-on-version.
- cert bundle rebuild (Netskope, wiped from `/tmp` on reboot)
- cargo `aws-lc-sys` download timeout → timeout/retry/no-multiplexing env
- delta `acceptance/build.rs` rustls cert failure → `.done` markers (+ ordering vs `make clean`)
- harmless `ld` "newer macOS version (15.0)" warnings from Rust `compiler_builtins`

**`fork-manifest.md`** — each entry: what / why / where / how-to-check-if-upstreamed / status.
- `timestamp_ntz`→TIMESTAMP, `variant`→VARIANT() type maps (`uc_utils.cpp`) — **needed**
- materialized-view backing-path (`uc_api.cpp`, via properties map) — **needed**
- credential READ fallback (`uc_table_set.cpp`) — **needed** (new this session)
- variant Parquet patch + `variant_legacy_encoding` registration — **upstreamed ≥ v1.5.4, do not re-apply**
- `duckdb_variant_fix.patch` (offset shift) — **upstreamed, obsolete**
- CI workflows (`BuildV1XX...yml`, `MainDistributionPipeline.yml`) + docs — **infra: adapt version strings on port**

## Honest expectations

Saves: version-relationship confusion, the submodule-revert footgun, the cert/cargo/acceptance
gotchas, and the "is X upstreamed?" rediscovery. Does **not** save: the multi-minute Rust build
wall-clock, or genuine live-debugging when a new class of runtime issue appears.

## Open items deferred to implementation

- Exact SKILL.md trigger phrasing and argument parsing (`/duckdb-version-upgrade [target]`).
- Precise seed content transcribed from `memory/build-env-gotchas.md` etc.
- Whether to slim memory files to pointers now or when the skill first runs.
