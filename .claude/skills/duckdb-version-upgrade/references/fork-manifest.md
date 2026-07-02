# Fork enhancements manifest

The enhancements this fork carries on top of upstream `duckdb/unity_catalog`, each with a
per-version status so an upgrade knows what to port, skip, or drop.

**Reconcile procedure (see SKILL.md Phase 4):** compute the raw fork delta with
`git diff $(git merge-base <old> <new>) <fork-branch> --name-status` — that's ground truth and
never misses a file. Then walk this manifest for the *reasoning*: is each item still **needed**,
already **upstreamed** (skip, else regress), **obsolete** (drop), or **infra** (adapt version
strings). Always VERIFY an "upstreamed" claim against the new source before skipping.

Each entry: **what / why / where / how-to-check-if-upstreamed / status / last-verified-version**.

---

## needed — port these

### Type mappings: `timestamp_ntz` and `variant`
- **what:** map UC type strings `timestamp_ntz`→`LogicalType::TIMESTAMP` and
  `variant`→`LogicalType::VARIANT()`.
- **why:** without them these columns throw "unknown type" during table load.
- **where:** `src/uc_utils.cpp`, `UCUtils::TypeToLogicalType` (additive `else if` branches).
- **check-if-upstreamed:** `grep -n 'timestamp_ntz\|"variant"' src/uc_utils.cpp` on the new base.
- **status:** needed · **last-verified:** v1.5.4

### Materialized-view backing path
- **what:** for `table_type == "MATERIALIZED_VIEW"` with empty `storage_location`, read
  `spark.internal.pipelines.backing_table_path` from the table properties and treat as DELTA.
- **why:** MVs otherwise have no storage location and can't be scanned.
- **where:** `src/uc_api.cpp`, `GetTables`. NOTE: in ≥ v1.5.4 upstream stores all properties in a
  `table_result.properties` map — port via the map (`properties.find(...)`), not a JSON re-parse.
- **check-if-upstreamed:** `grep -n 'backing_table_path\|MATERIALIZED_VIEW' src/uc_api.cpp`.
- **status:** needed · **last-verified:** v1.5.4

### Credential READ fallback
- **what:** in `RefreshCredentials`, request `READ_WRITE` temp credentials only when the catalog
  is attached writable; on failure, retry with `READ`. Lets a read-only principal query a
  normally-attached catalog without needing `READ_ONLY`.
- **why:** a read-write attach requests READ_WRITE creds; a principal with only SELECT gets a 403
  `PERMISSION_DENIED (no MODIFY)`. The fallback degrades gracefully.
- **where:** `src/storage/uc_table_set.cpp`, `TableInformation::RefreshCredentials` (try/catch).
- **check-if-upstreamed:** `grep -n 'want_write\|catch' src/storage/uc_table_set.cpp`; also check
  whether upstream changed `GetTableCredentials`'s `write` handling.
- **status:** needed (added 2026-07-02; not upstream) · **last-verified:** v1.5.4

## upstreamed — DO NOT re-apply (would regress)

### Variant Parquet structural detection + `variant_legacy_encoding` setting
- **what (historical):** the v1.5.0 fork patched `parquet_reader.cpp` to add `IsVariantType()` +
  a `variant_legacy_encoding` gate, and registered a `variant_legacy_encoding` extension option,
  to decode Databricks legacy variant (STRUCT of value/metadata BLOBs, no annotation).
- **now:** fully upstreamed in DuckDB ≥ v1.5.4 — native `IsVariantType()` in
  `parquet_reader.cpp`, gated by a native `variant_legacy_encoding` parquet option that the delta
  extension auto-enables via the internal `__delta_only_variant_encoding_enabled` setting.
- **check-if-upstreamed:**
  `grep -n 'IsVariantType' duckdb/extension/parquet/parquet_reader.cpp` (native def present) and
  `grep -rn '__delta_only_variant_encoding_enabled' duckdb/` (core setting present).
- **status:** upstreamed ≥ v1.5.4 — **DO NOT re-apply** (a second `IsVariantType` = duplicate
  definition = compile error; registering `variant_legacy_encoding` = a dead, unread setting).
  · **last-verified:** v1.5.4

### `duckdb_variant_fix.patch` (variant decoder offset shift)
- **what (historical):** flipped `OFFSET_SIZE_MINUS_ONE_SHIFT` 5→6 in `variant_binary_decoder.cpp`.
- **check-if-upstreamed:** `grep OFFSET_SIZE_MINUS_ONE_SHIFT
  duckdb/extension/parquet/reader/variant/variant_binary_decoder.cpp` — if already `6`, obsolete.
- **status:** obsolete/upstreamed ≥ v1.5.4 · **last-verified:** v1.5.4

## infra — adapt version strings on port

### CI workflows + docs
- **what:** `BuildV1XX WithArtifacts.yml` (per-version build+artifact workflow),
  `MainDistributionPipeline.yml` (`duckdb_version` pin), `CLAUDE.md`, `README_V1XX.md`.
- **how:** copy the prior-version file, replace every `vX.Y.Z` with the target, remove any
  obsolete patch instructions (the variant patch is upstreamed), refresh the enhancements list.
- **status:** infra — regenerate per upgrade · **last-verified:** v1.5.4
