---
name: duckdb-version-upgrade
description: Upgrade this Unity Catalog extension fork to a new DuckDB version end-to-end — version discovery across the duckdb + extension-ci-tools submodules and the delta extension, submodule bumping, building through this machine's known build-environment gotchas, porting fork enhancements while detecting what has been upstreamed, and live verification. Use when the user says "upgrade DuckDB", "bump to vX.Y.Z", "update the extension to a new DuckDB release", "move to the next DuckDB version", or similar.
---

# DuckDB Version Upgrade

Drives a DuckDB version upgrade for this Unity Catalog extension fork, one checkpointed phase
at a time. It encodes the workflow, the machine-specific build gotchas, and the fork-porting
reasoning discovered over prior upgrades so they aren't rediscovered each time.

## When to use

The user wants to move the fork to a new DuckDB release (e.g. `v1.5.4` → `v1.5.5`, or a minor
bump like `1.5` → `1.6`). Invoke as `/duckdb-version-upgrade [target-version]`; if no target is
given, ask (or resolve "latest stable" in Phase 1).

## Honest expectations — what this does and does NOT save

**Saves (rediscovery time):** version-relationship confusion across the three moving parts, the
`git submodule update` revert footgun, the cert/cargo/acceptance build gotchas, and the
"is this fork patch already upstreamed?" investigation.

**Does NOT save:** the Rust `delta-kernel` + `aws-lc-sys` compile wall-clock over the ~1 MB/s
corporate proxy (irreducible — automation doesn't make bytes arrive faster), or genuine
live-debugging when a brand-new class of runtime issue appears. Set this expectation with the
user up front so a 30-minute build isn't mistaken for the skill hanging.

## Operating principle: checkpoint every phase

Run one phase, show the result, get a go-ahead before the next. The risky transitions
(force-updating submodules, committing, pushing) never happen without explicit confirmation.

## Version-set derivation (the method — do NOT rely on a stale table)

Every upgrade must resolve a **trio** of versions. The three parts version *differently* — this
asymmetry is the #1 source of confusion:

- **duckdb core** — numbered git **tags**:
  `git ls-remote --tags https://github.com/duckdb/duckdb 'vX.Y.*'`
  Pick the target tag (e.g. `v1.5.5`).
- **extension-ci-tools** — per-version **branches** (NOT tags):
  `git ls-remote --heads https://github.com/duckdb/extension-ci-tools 'vX.Y*'`
  Pick the branch matching the DuckDB version (e.g. `v1.5.5`, or the closest `vX.Y` line).
- **duckdb-delta** — **codename branches**, NO numbered tags at all:
  `git ls-remote --heads https://github.com/duckdb/duckdb-delta`
  The 1.5 line is `v1.5-variegata`. For a new minor (e.g. 1.6) the codename CHANGES — you must
  **derive** it (inspect the branch list; match the branch whose pinned duckdb submodule / naming
  corresponds to the target minor). Resolve the chosen branch's **tip to a commit SHA**
  (`git ls-remote https://github.com/duckdb/duckdb-delta <branch>`) and pin that SHA — never a
  moving branch ref — in `extension_config.cmake`.

Report the resolved trio to the user; do not persist a version→codename table (it goes stale).

## Phases

### Phase 0 — Preconditions (fail fast)
1. Working tree clean or committed (else ask to stash). Record baseline: `git rev-parse HEAD`
   (kept for rollback).
2. Confirm the current branch; create/checkout the target version branch.
3. Cheap probes before any long build:
   - cert bundle `/tmp/combined-certs.pem` exists (rebuilt in Phase 3 if not); Netskope source
     certs present at `/Library/Application Support/Netskope/STAgent/download/{nscacert.pem,nstenantcert.pem}`.
   - target `extension-ci-tools` branch exists (`git ls-remote --heads`).
   - target `duckdb-delta` codename branch exists and resolves to a SHA.
4. Checkpoint: present baseline commit + probe results.

### Phase 1 — Discover version set
Apply the derivation method above. Present the resolved trio (duckdb tag, ci-tools branch, delta
codename + SHA). Checkpoint: confirm target.

### Phase 2 — Bump submodules + delta pin
```bash
git -C duckdb checkout <duckdb-tag>
git -C extension-ci-tools checkout <ci-tools-branch>
git add duckdb extension-ci-tools        # stage the gitlinks
```
**NEVER run `git submodule update` here** — it reverts each submodule to the commit the
superproject currently records, silently undoing the checkout. (Its one legitimate use is
rollback, Phase 6.)

Then set the delta pin in `extension_config.cmake`: `GIT_TAG <delta-codename-tip-SHA>`.
Checkpoint.

### Phase 3 — Build (preemptive gotchas + diagnostic playbook)
Apply known gotchas from `references/gotchas.md` as **setup**, in this order (ordering matters):
1. Rebuild `/tmp/combined-certs.pem` (system certs + Netskope CAs) if missing/stale.
2. `make clean` — required on a version change (stale FetchContent/CMake cache otherwise
   conflicts). NOTE: this wipes `build/`, including any acceptance `.done` markers.
3. Start `make release` with the cargo env: `CARGO_HTTP_TIMEOUT=300 CARGO_NET_RETRY=10
   CARGO_HTTP_MULTIPLEXING=false CARGO_HTTP_CAINFO=/tmp/combined-certs.pem
   SSL_CERT_FILE=/tmp/combined-certs.pem REQUESTS_CA_BUNDLE=/tmp/combined-certs.pem`.
4. When the delta build reaches the `acceptance` crate, its `build.rs` will try to download DAT
   test data over rustls and fail on the Netskope CA. **After configure has repopulated the
   delta FetchContent source**, create the `.done` markers (see `references/gotchas.md`) and
   resume. (They can't be created earlier — `make clean` and the fetch would erase them.)

**Diagnostic playbook** (for anything not already known):
1. The top-level `make` error is NEVER the root cause — read the real sub-log, e.g.
   `build/release/rust/src/delta_kernel-stamp/delta_kernel-build-err.log`.
2. Classify: (a) network/cert → cert bundle or cargo timeout; (b) build-script download → offline
   marker / `.done` file; (c) API/version mismatch → wrong delta pin or ci-tools branch;
   (d) genuine code break → a fork port needs adapting (Phase 4 territory).
3. Fix minimally and resume — do NOT `make clean` again unless the version itself changed.
4. Stage the new symptom→cause→fix as a proposed diff to `references/gotchas.md` (applied in
   Phase 6, only after the build is green).

Checkpoint: build green. Harmless `ld` warnings about "newer macOS version (15.0) than being
linked (13.3)" from Rust `compiler_builtins` are expected — ignore them.

### Phase 4 — Port fork enhancements
Ground truth (never misses a file):
```bash
git diff $(git merge-base <old-release-branch> <this-branch>) <fork-branch> --name-status
```
Reconcile each changed item against `references/fork-manifest.md`:
- **needed** → port it, adapting to the new upstream shapes (e.g. a struct/field that changed).
- **upstreamed** → before skipping, VERIFY it's really upstreamed (grep the new duckdb/delta
  source for the native implementation). Then skip — re-applying would regress (e.g. a duplicate
  `IsVariantType` definition = compile error).
- **obsolete** → drop, and note why.

**Signature-drift branch:** if a "needed" port no longer applies or fails to compile because a
DuckDB internal changed (a renamed/reshaped API the port depends on — `SecretManager`,
`AccessMode`, `LogicalType`, a properties container, etc.), STOP and reconcile the hunk with the
human. Do not force it. This is the most likely multi-hour sink; surface it, don't bury it.

Rebuild incrementally to confirm still-green. Checkpoint: review diffs.

### Phase 5 — Verify
- **Offline (always):** load delta + unity_catalog into the freshly built binary; assert both are
  `loaded`, and that the `unity_catalog` and `uc` secret types register.
- **Live (the verification that actually matters):** if `DATABRICKS_TOKEN` (+ endpoint + region)
  are in the environment, `CREATE SECRET` → `ATTACH` → run a filtered `SELECT` against a real
  table. The offline smoke test canNOT catch credential/scan regressions (a prior upgrade's
  READ_WRITE-vs-READ 403 only surfaced on a real query). Skip cleanly if no token is present.
- **Secrets hygiene (mandatory):** read the token from an env var only. Never inline it in a SQL
  file or shell command, never echo it, never write it into a reference or committed file.

Checkpoint.

### Phase 6 — Commit + reports
- Stage the logical change set (submodule bumps + delta pin + ported source + any new
  artifacts). Use a structured commit message. Commit ONLY on user confirmation; push ONLY if
  asked. (Check the user's commit-batching preference — they may want this folded into a larger
  batch.)
- **Doc-drift report (required):** scan repo docs/instructions (CLAUDE.md, README, project
  instructions) for anything now describing an obsolete workflow (e.g. re-applying a patch that
  got upstreamed). Report it even if not rewriting.
- **Propose knowledge diffs:** for every new gotcha or upstreamed-status change discovered this
  run, propose a version+date-tagged diff to `references/gotchas.md` / `references/fork-manifest.md`
  and apply on approval. (Propose-on-success only — never auto-append mid-run, to avoid recording
  a red-herring "fix".)
- **Rollback (if aborting a half-done upgrade):** `git checkout <baseline-commit>` for the
  superproject, then `git submodule update --init --recursive` to restore the submodules to the
  recorded (baseline) commits — the one time its reverting behavior is what you want.

## Reference files

- `references/gotchas.md` — build-environment fixes for this machine (cert bundle, cargo
  timeout, delta acceptance `.done` markers). Canonical; grows via propose-diff-on-success.
- `references/fork-manifest.md` — the fork's enhancements with per-version status
  (needed / upstreamed / obsolete / infra) and how to check if each is upstreamed.
