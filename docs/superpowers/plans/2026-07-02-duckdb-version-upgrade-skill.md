# duckdb-version-upgrade Skill Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a reusable Claude Code skill that drives DuckDB version upgrades for this Unity Catalog extension fork end-to-end, and complete the remaining v1.5.4 port artifacts in the same work batch.

**Architecture:** A project skill at `.claude/skills/duckdb-version-upgrade/` — a stable `SKILL.md` (7-phase workflow + version-set derivation method + build-failure diagnostic playbook) plus two canonical, committed knowledge files under `references/` (seeded from the current Claude memory). Plus the outstanding v1.5.4 ports (CI workflows, docs) that belong to this upgrade. A targeted `.gitignore` tracks the skill while keeping `.claude/settings*.json` (which holds a real token) ignored.

**Tech Stack:** Markdown (skill + docs), YAML (GitHub Actions), git (submodules + gitignore). No compiled code in this plan; the extension itself is already built green against v1.5.4.

## Global Constraints

- **NO COMMITS until the final task.** The user batches all related changes into one commit+push at the end. Every task except the last ends at *verification*, never `git commit`. (See memory `commit-batching-preference`.)
- **`.claude/settings.json` and `.claude/settings.local.json` MUST stay untracked** — `settings.local.json` contains a real `DATABRICKS_TOKEN` in its allow-list. Only `.claude/skills/` is tracked.
- **Version-adapt on port:** every `v1.5.0` string in copied artifacts becomes the current target `v1.5.4` (branch names, `duckdb_version`, `ci_tools_version`, artifact names, prose).
- **Remove obsolete instructions on port:** the variant Parquet patch workflow (`scripts/patch_parquet_variant.sh`, `parquet_variant_legacy.patch`, `duckdb_variant_fix.patch`) is upstreamed into DuckDB ≥ v1.5.4 — ported docs must NOT instruct re-applying it (doing so causes a duplicate-`IsVariantType` compile error).
- **Secrets hygiene:** any live-Databricks verification uses env vars only; never inline a token in a file or command, never echo it, never write it to a reference file.
- Skill file naming follows Claude Code convention: `SKILL.md` with YAML frontmatter (`name`, `description`).

## File Structure

- Create: `.claude/skills/duckdb-version-upgrade/SKILL.md` — the workflow, derivation method, diagnostic playbook (stable).
- Create: `.claude/skills/duckdb-version-upgrade/references/gotchas.md` — build-env fixes (grows via propose-diff-on-success).
- Create: `.claude/skills/duckdb-version-upgrade/references/fork-manifest.md` — fork enhancements + per-version status.
- Create: `.gitignore` (repo root) — track `.claude/skills/`, ignore `.claude/settings*.json`.
- Create: `.github/workflows/BuildV154WithArtifacts.yml` — from the v1.5.0 workflow, version-adapted.
- Modify: `.github/workflows/MainDistributionPipeline.yml` — `duckdb_version` → `v1.5.4`.
- Create: `CLAUDE.md` — project instructions, v1.5.4-correct, no variant-patch workflow.
- Create: `README_V154.md` — from `README_V150.md` (on the `v1.5.0` branch), version-adapted.
- Modify (memory, NOT committed): `build-env-gotchas.md`, `variant-legacy-patch.md`, `repo-structure.md` → slim to pointers at the skill.

---

### Task 1: Skill scaffold + SKILL.md

**Files:**
- Create: `.claude/skills/duckdb-version-upgrade/SKILL.md`

**Interfaces:**
- Produces: the skill invoked as `/duckdb-version-upgrade [target-version]`. References at `references/gotchas.md` and `references/fork-manifest.md` (created in Tasks 2–3) are read by Phases 3–4.

- [ ] **Step 1: Create the skill directory and SKILL.md frontmatter**

```markdown
---
name: duckdb-version-upgrade
description: Upgrade this Unity Catalog extension fork to a new DuckDB version end-to-end — version discovery across submodules + delta, submodule bumping, build with known build-environment gotchas, porting fork enhancements while detecting what's been upstreamed, and live verification. Use when the user says "upgrade DuckDB", "bump to vX.Y.Z", "update the extension to a new DuckDB release", or similar.
---
```

- [ ] **Step 2: Write the "When to use / scope / honest expectations" section**

Content: one paragraph that the skill saves *rediscovery* time (version relationships, submodule-revert footgun, build gotchas, upstreamed-detection), NOT compile wall-clock (~1 MB/s proxy Rust build is irreducible) or genuine live-debugging. Checkpoints between phases.

- [ ] **Step 3: Write the "Version-set derivation" method section (stable, not a data table)**

Document how to resolve the target trio for an arbitrary DuckDB version:
- **duckdb core**: numbered tag `git ls-remote --tags https://github.com/duckdb/duckdb 'vX.Y.*'`.
- **extension-ci-tools**: per-version **branch** (not tag): `git ls-remote --heads https://github.com/duckdb/extension-ci-tools 'vX.Y*'`.
- **duckdb-delta**: **codename branch** (no numbered tags). `git ls-remote --heads https://github.com/duckdb/duckdb-delta` and match the branch whose line matches the DuckDB minor (e.g. `v1.5-variegata` for the 1.5.x line). Resolve its tip to a commit SHA for a reproducible pin. If the minor line changed (e.g. 1.6), the codename will differ — derive it, do not assume.
- Record the resolved trio for the run (report to user; do not maintain a stale mapping table).

- [ ] **Step 4: Write Phase 0 — Preconditions**

Steps the skill runs: working tree clean/committed (or explicit stash); record baseline commit `git rev-parse HEAD` for rollback; confirm/create target branch; probe `/tmp/combined-certs.pem` exists and Netskope source certs exist at `/Library/Application Support/Netskope/STAgent/download/{nscacert.pem,nstenantcert.pem}`; confirm target ci-tools branch and delta codename branch exist via `git ls-remote`. Fail fast before any long build. Checkpoint.

- [ ] **Step 5: Write Phase 1 — Discover version set**

Apply the derivation method; present the resolved trio (duckdb tag, ci-tools branch, delta codename+SHA). Checkpoint: confirm target.

- [ ] **Step 6: Write Phase 2 — Bump submodules + delta pin**

Exact commands, with the footgun called out:
```bash
git -C duckdb checkout <duckdb-tag>
git -C extension-ci-tools checkout <ci-tools-branch>
git add duckdb extension-ci-tools        # stage gitlinks
# NEVER run `git submodule update` here — it REVERTS to the recorded gitlink.
```
Then set delta `GIT_TAG` in `extension_config.cmake` to the resolved codename-tip commit SHA. Checkpoint.

- [ ] **Step 7: Write Phase 3 — Build (preemptive gotchas + diagnostic playbook)**

Setup ordering (critical): (1) rebuild cert bundle; (2) `make clean`; (3) start `make release` with the cargo env vars; (4) **after configure repopulates the delta FetchContent source**, create acceptance `.done` markers, then resume. Reference `references/gotchas.md` for exact commands. Include the diagnostic playbook: read the real sub-log (not the make error), classify (network/cert · build-script download · API/version mismatch · code break), fix minimally, resume, stage a propose-diff for `gotchas.md`. Checkpoint: build green (harmless `ld` macOS-SDK warnings expected).

- [ ] **Step 8: Write Phase 4 — Port fork enhancements**

Ground truth: `git diff $(git merge-base <old-branch> <new-branch>) <fork-branch> --name-status`. Reconcile each against `references/fork-manifest.md`: needed → port (adapt to new upstream shapes); upstreamed → **verify by grepping the new duckdb/delta source**, then skip; obsolete → drop + note. Signature-drift branch: if a port won't apply/compile because a DuckDB internal changed, stop and reconcile with the human — do not force. Rebuild incrementally. Checkpoint: review diffs.

- [ ] **Step 9: Write Phase 5 — Verify**

Offline (always): load UC + delta into the new binary, assert extensions loaded + `unity_catalog`/`uc` secret types register. Live (recommended real proof): if `DATABRICKS_TOKEN`/endpoint/region in env, `CREATE SECRET` → `ATTACH` → filtered `SELECT`; note this is what catches credential/scan regressions the offline test cannot. Secrets hygiene: env-var only. Skip live cleanly if no token. Checkpoint.

- [ ] **Step 10: Write Phase 6 — Commit + reports**

Stage the logical set (submodule bumps + delta pin + ports); structured commit message; commit only on confirm; push only if asked. Doc-drift report (required): flag repo docs/instructions still describing obsolete workflows. Propose knowledge diffs (version+date tagged) to `gotchas.md`/`fork-manifest.md` for new findings; apply on approval. Rollback path: restore baseline commit + `git submodule update` (the one legitimate use of its reverting behavior).

- [ ] **Step 11: Verify SKILL.md coherence**

Run: `grep -c '^### Phase' .claude/skills/duckdb-version-upgrade/SKILL.md`
Expected: `7` (Phases 0–6).
Run: `grep -n 'git submodule update' .claude/skills/duckdb-version-upgrade/SKILL.md`
Expected: appears only with the "NEVER" warning (Phase 2) and the rollback note (Phase 6) — nowhere else.
Confirm frontmatter has `name:` and `description:`.

---

### Task 2: Seed references/gotchas.md

**Files:**
- Create: `.claude/skills/duckdb-version-upgrade/references/gotchas.md`

**Interfaces:**
- Consumes: content from Claude memory `build-env-gotchas.md`.
- Produces: the build-gotchas store Phase 3 reads; entries appended via propose-diff-on-success.

- [ ] **Step 1: Write the file header + format note**

Header explaining each entry is `symptom → cause → fix → verified-on-version`, and that new entries are proposed as diffs only after a green build, tagged with version + date.

- [ ] **Step 2: Transcribe the four seeded gotchas (verbatim commands from memory `build-env-gotchas.md`)**

1. **Cert bundle** — `/tmp/combined-certs.pem` wiped on reboot; rebuild:
```bash
cat /etc/ssl/cert.pem \
    "/Library/Application Support/Netskope/STAgent/download/nscacert.pem" \
    "/Library/Application Support/Netskope/STAgent/download/nstenantcert.pem" \
    > /tmp/combined-certs.pem
```
Build env: `CARGO_HTTP_CAINFO`, `SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE` = that path.
2. **Cargo `aws-lc-sys` download timeout** — parallel downloads saturate the ~1 MB/s proxy; fix: `CARGO_HTTP_TIMEOUT=300 CARGO_NET_RETRY=10 CARGO_HTTP_MULTIPLEXING=false`.
3. **delta `acceptance/build.rs` rustls cert failure** (`InvalidCertificate(UnknownIssuer)`) — build script downloads DAT test data over rustls (rejects Netskope CA). Fix + ordering:
```bash
ACC=build/release/rust/src/delta_kernel/acceptance
mkdir -p "$ACC/tests/dat" "$ACC/workloads"
printf 'done' > "$ACC/tests/dat/.done"; printf 'done' > "$ACC/workloads/.done"
```
ORDERING: `make clean` wipes `build/`; create markers AFTER configure repopulates delta, then resume.
4. **Harmless `ld` warning** — "object file … built for newer 'macOS' version (15.0) than being linked (13.3)" from Rust `compiler_builtins`; ignore.

- [ ] **Step 3: Add the "full working recipe" block**

The from-scratch recipe from memory (cert bundle → clean + build with env → markers on acceptance failure → resume) plus the note that `ninja` is absent locally (Make fallback, fine).

- [ ] **Step 4: Verify**

Run: `grep -c 'verified-on' .claude/skills/duckdb-version-upgrade/references/gotchas.md`
Expected: ≥ 4 (one per seeded gotcha).
Run: `grep -c 'combined-certs.pem' .claude/skills/duckdb-version-upgrade/references/gotchas.md`
Expected: ≥ 2.

---

### Task 3: Seed references/fork-manifest.md

**Files:**
- Create: `.claude/skills/duckdb-version-upgrade/references/fork-manifest.md`

**Interfaces:**
- Consumes: the fork delta (`git merge-base` diff) + upstreamed-status findings from this session; memory `variant-legacy-patch.md`, `repo-structure.md`.
- Produces: the manifest Phase 4 reconciles against.

- [ ] **Step 1: Write header + entry format**

Each entry: `what / why / where (file) / how-to-check-if-upstreamed / status(needed|upstreamed|obsolete|infra) / last-verified-version`.

- [ ] **Step 2: Transcribe the manifest entries**

- `timestamp_ntz`→TIMESTAMP, `variant`→VARIANT() — `src/uc_utils.cpp` — **needed** — v1.5.4.
- Materialized-view backing-path (`spark.internal.pipelines.backing_table_path`) — `src/uc_api.cpp` (via `properties` map in ≥v1.5.4) — **needed** — v1.5.4.
- Credential READ fallback (try READ_WRITE, on failure retry READ) — `src/storage/uc_table_set.cpp` `RefreshCredentials` — **needed** (new this session) — v1.5.4.
- Variant Parquet patch + `variant_legacy_encoding` setting registration — check: `grep IsVariantType duckdb/extension/parquet/parquet_reader.cpp` and `grep __delta_only_variant_encoding_enabled` — **upstreamed ≥ v1.5.4, DO NOT re-apply** (duplicate-definition compile error) — v1.5.4.
- `duckdb_variant_fix.patch` (offset shift 5→6) — check `OFFSET_SIZE_MINUS_ONE_SHIFT` value in `variant_binary_decoder.cpp` — **obsolete, upstreamed** — v1.5.4.
- CI workflows (`BuildV1XX...yml`, `MainDistributionPipeline.yml`) + docs (`CLAUDE.md`, `README_V1XX.md`) — **infra: adapt version strings on port** — v1.5.4.

- [ ] **Step 3: Add the reconcile procedure reference**

Short note pointing back to SKILL.md Phase 4: git diff = ground truth (never miss a file); manifest carries the reasoning (upstreamed-detection).

- [ ] **Step 4: Verify**

Run: `grep -cE 'status.*(needed|upstreamed|obsolete|infra)' .claude/skills/duckdb-version-upgrade/references/fork-manifest.md`
Expected: ≥ 6.
Run: `grep -c 'DO NOT re-apply' .claude/skills/duckdb-version-upgrade/references/fork-manifest.md`
Expected: ≥ 1.

---

### Task 4: Targeted .gitignore for .claude

**Files:**
- Create: `.gitignore` (repo root) — or modify if one already exists (check first).

**Interfaces:**
- Produces: `.claude/skills/` trackable; `.claude/settings*.json` ignored.

- [ ] **Step 1: Check for an existing root .gitignore**

Run: `test -f .gitignore && cat .gitignore || echo "NO ROOT GITIGNORE"`
(There is a root `.gitignore` per the repo listing — append to it, don't overwrite.)

- [ ] **Step 2: Append the targeted .claude rules**

```gitignore
# Claude Code: track skills, never local settings (settings.local.json holds a real token)
.claude/*
!.claude/skills/
!.claude/skills/**
.claude/settings.json
.claude/settings.local.json
```

- [ ] **Step 3: Verify the ignore rules behave**

Run: `git check-ignore -v .claude/settings.local.json .claude/settings.json`
Expected: both matched (ignored).
Run: `git check-ignore .claude/skills/duckdb-version-upgrade/SKILL.md || echo "TRACKED (correct)"`
Expected: `TRACKED (correct)`.
Run: `git status --porcelain .claude/skills/ | head`
Expected: shows the skill files as untracked-but-addable (`??`).

---

### Task 5: Port CI workflows to v1.5.4

**Files:**
- Create: `.github/workflows/BuildV154WithArtifacts.yml`
- Modify: `.github/workflows/MainDistributionPipeline.yml`

**Interfaces:**
- Consumes: `git show v1.5.0:.github/workflows/BuildV150WithArtifacts.yml` as the source.

- [ ] **Step 1: Generate the v1.5.4 build workflow from the v1.5.0 one**

Run: `git show v1.5.0:.github/workflows/BuildV150WithArtifacts.yml > .github/workflows/BuildV154WithArtifacts.yml`
Then replace every `v1.5.0` → `v1.5.4` in the new file (name, `branches:` triggers, `duckdb_version`, `ci_tools_version`, `deploy_latest` ref, artifact names, `$GITHUB_STEP_SUMMARY` prose, concurrency group). Keep the `exclude_archs` list unchanged.

- [ ] **Step 2: Bump MainDistributionPipeline.yml**

Modify `.github/workflows/MainDistributionPipeline.yml`: change `duckdb_version: &duckdb_ref v1.5.1` → `v1.5.4`. Leave `ci_tools_version` and the reusable-workflow `@v1.5.0` refs as-is unless the target ci-tools branch dictates otherwise (note in the skill: reusable-workflow refs track ci-tools availability, not the duckdb version).

- [ ] **Step 3: Verify**

Run: `grep -c 'v1\.5\.0' .github/workflows/BuildV154WithArtifacts.yml`
Expected: `0` (all bumped).
Run: `grep -c 'v1\.5\.4' .github/workflows/BuildV154WithArtifacts.yml`
Expected: ≥ 8.
Run: `grep 'duckdb_version' .github/workflows/MainDistributionPipeline.yml`
Expected: shows `v1.5.4`.
Run: `python3 -c "import yaml,sys; [yaml.safe_load(open(f)) for f in ['.github/workflows/BuildV154WithArtifacts.yml','.github/workflows/MainDistributionPipeline.yml']]; print('YAML OK')"`
Expected: `YAML OK`.

---

### Task 6: Port docs (CLAUDE.md + README_V154.md), corrected

**Files:**
- Create: `CLAUDE.md`
- Create: `README_V154.md`

**Interfaces:**
- Consumes: `git show v1.5.0:CLAUDE.md` and `git show v1.5.0:README_V150.md` as sources.

- [ ] **Step 1: Generate CLAUDE.md from the v1.5.0 version, corrected**

Run: `git show v1.5.0:CLAUDE.md > CLAUDE.md`
Then edit: bump version references v1.5.0→v1.5.4; **remove the entire "Required Patches" section and the variant-patch pitfalls** (the patch is upstreamed — keep only a one-line note: "VARIANT legacy decoding is native in DuckDB ≥ v1.5.4 and auto-enabled by the delta extension; no patch needed"); update the "Custom Enhancements" list to reflect the v1.5.4 ports (type mappings, MV path, credential READ fallback) and drop variant-patch/`variant_legacy_encoding`-registration items; add a pointer to the `duckdb-version-upgrade` skill for future upgrades.

- [ ] **Step 2: Generate README_V154.md from README_V150.md, corrected**

Run: `git show v1.5.0:README_V150.md > README_V154.md`
Then replace v1.5.0→v1.5.4 throughout (submodule commit `08e34c447b`, ci-tools branch, artifact names, the `BuildV154WithArtifacts.yml` reference); remove any variant-patch install instructions.

- [ ] **Step 3: Verify no obsolete patch instructions survive**

Run: `grep -niE 'patch_parquet_variant|parquet_variant_legacy|duckdb_variant_fix|re-apply.*patch' CLAUDE.md README_V154.md`
Expected: no matches (empty).
Run: `grep -c 'v1\.5\.4' README_V154.md`
Expected: ≥ 3.

---

### Task 7: Slim memory files to pointers (NOT committed — memory)

**Files (in Claude memory dir, outside the repo):**
- Modify: `build-env-gotchas.md`, `variant-legacy-patch.md`, `repo-structure.md` in `/Users/vinaykl/.claude/projects/-Users-vinaykl-PycharmProjects-unity-catalog-fork/memory/`

**Interfaces:**
- Consumes: nothing new; the canonical content now lives in the skill's `references/`.

- [ ] **Step 1: Replace the bulk of build-env-gotchas.md with a pointer**

Keep frontmatter; body becomes a short pointer: "Canonical build-environment gotchas now live in `.claude/skills/duckdb-version-upgrade/references/gotchas.md` (committed). See the skill for the full recipe." Link `[[repo-structure]]`.

- [ ] **Step 2: Add a pointer line to variant-legacy-patch.md**

Prepend a note: "SUPERSEDED for ≥ v1.5.4 — variant legacy decoding is upstreamed and auto-enabled; the patch below applies only to the v1.5.0 line. See the `duckdb-version-upgrade` skill / `references/fork-manifest.md`." Keep the historical detail for the v1.5.0 branch.

- [ ] **Step 3: Update MEMORY.md index**

Adjust the pointers so the gotchas/patch entries note the skill is now canonical.

- [ ] **Step 4: Verify**

Run: `grep -c 'references/gotchas.md' /Users/vinaykl/.claude/projects/-Users-vinaykl-PycharmProjects-unity-catalog-fork/memory/build-env-gotchas.md`
Expected: ≥ 1.
(No commit — memory is not part of the repo.)

---

### Task 8: FINAL — batch commit + push everything

**Files:** all of the above plus the already-pending v1.5.4 upgrade changes.

**Interfaces:**
- Consumes: everything from Tasks 1–6 (repo files) + the pre-existing uncommitted upgrade work.

- [ ] **Step 1: Review the full staged set**

Run:
```bash
git add duckdb extension-ci-tools extension_config.cmake \
  src/uc_utils.cpp src/uc_api.cpp src/storage/uc_table_set.cpp \
  .gitignore .claude/skills/ \
  .github/workflows/BuildV154WithArtifacts.yml .github/workflows/MainDistributionPipeline.yml \
  CLAUDE.md README_V154.md \
  docs/superpowers/specs/2026-07-02-duckdb-version-upgrade-skill-design.md \
  docs/superpowers/plans/2026-07-02-duckdb-version-upgrade-skill.md
git status
git diff --cached --stat
```
Expected: all intended files staged; **`.claude/settings.json` / `settings.local.json` NOT staged**; the stray untracked `source` blob NOT staged.

- [ ] **Step 2: Confirm no secrets staged**

Run: `git diff --cached | grep -niE 'dapi[a-z0-9]{20,}|eyJ[A-Za-z0-9_-]{20,}|BEGIN (RSA|EC|OPENSSH) PRIVATE KEY' | head`
Expected: empty (no token/JWT/key in the diff).

- [ ] **Step 3: Commit (only after user confirms)**

```bash
git commit -m "Upgrade to DuckDB v1.5.4 + add duckdb-version-upgrade skill

- Bump duckdb (08e34c447b) + extension-ci-tools submodules to v1.5.4
- Pin delta extension to v1.5-variegata tip in extension_config.cmake
- Port fork enhancements: timestamp_ntz/variant type maps, materialized-view
  backing path, and a credential READ fallback (try READ_WRITE, fall back to READ)
- Drop upstreamed variant Parquet patches (native in DuckDB >= v1.5.4)
- Add .claude/skills/duckdb-version-upgrade (workflow + gotchas + fork manifest)
- Port CI (BuildV154WithArtifacts.yml) + docs (CLAUDE.md, README_V154.md), v1.5.4-correct
- Track .claude/skills/ while keeping .claude/settings*.json ignored

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

- [ ] **Step 4: Push (only if user asks)**

Run: `git push -u origin v1.5.4`
Expected: creates `origin/v1.5.4` (branch is currently local-only).

- [ ] **Step 5: Verify clean end state**

Run: `git status`
Expected: working tree clean except intentionally-untracked `source`, `.claude/settings*.json`, and any build artifacts.

## Self-Review

**Spec coverage:** SKILL.md 7 phases + derivation + playbook (Task 1) ✓; seed gotchas (Task 2) ✓; seed fork-manifest (Task 3) ✓; targeted .gitignore (Task 4) ✓; CI ports (Task 5) ✓; doc ports corrected (Task 6) ✓; memory slimming (Task 7) ✓; batched final commit, nothing committed earlier (Task 8, Global Constraints) ✓; propose-diff-on-success + doc-drift + rollback + secrets hygiene encoded in SKILL.md phases (Task 1 Steps 7–10) ✓.

**Placeholder scan:** commands and content are concrete; prose sections (SKILL.md phase bodies) specify exact commands/ordering. Large final prose is transcription from named memory files, not "TBD".

**Type consistency:** file paths consistent across tasks (`.claude/skills/duckdb-version-upgrade/{SKILL.md,references/gotchas.md,references/fork-manifest.md}`); the `.gitignore` allow/ignore rules in Task 4 match the staging expectations in Task 8 Step 1.
