# DuckDB Unity Catalog Extension

DuckDB extension (C++17) that connects DuckDB to Databricks Unity Catalog, enabling discovery and scanning of Delta Tables via the UC REST API. The extension implements DuckDB's catalog interface so attached UC catalogs appear as native DuckDB catalogs.

- **Status**: Experimental / proof-of-concept. Many write operations throw `NotImplementedException`.
- **Current branch**: `v1.5.0` (pinned to DuckDB v1.5.0). `main` tracks upstream development.
- **Platforms**: linux_amd64, linux_arm64, osx_amd64, osx_arm64. **Windows is NOT supported.**

## Build & Test

```bash
make pull              # Initialize/update git submodules (required before first build)
make release           # Release build (CMake + Ninja -> build/release/)
make debug             # Debug build (-> build/debug/)
make clean             # Remove build/ directory
make format            # Auto-fix code formatting via clang-format
make format-check      # Check formatting without fixing
```

### Prerequisites

- CMake 3.5+, C++17 compiler, Ninja (optional, used in CI via `GEN=ninja`)
- Rust toolchain (required by the Delta extension dependency)
- Submodules MUST be initialized first: `make pull`

### Running Tests

```bash
make test_release      # Run all SQLLogicTests (release build)
make test              # Alias for test_release

# Run specific tests
./build/release/test/unittest "test/sql/databricks/basic.test"
./build/release/test/unittest "test/sql/local_oss_unity_catalog/*"
```

### Test Environment Variables

| Test suite | Required env vars |
|---|---|
| `test/sql/databricks/` | `DATABRICKS_TOKEN`, `DATABRICKS_ENDPOINT`, `DATABRICKS_REGION` |
| `test/sql/databricks/write_tests/` | Above + `DATABRICKS_WRITE_TEST_CATALOG`, `DATABRICKS_WRITE_TEST_SCHEMA` |
| `test/sql/local_oss_unity_catalog/` | `UC_TEST_SERVER_RUNNING=1` (server on `http://127.0.0.1:8080`) |

## Architecture

```
Extension Load (unity_catalog_extension.cpp)
  |- Secret registration (TYPE UNITY_CATALOG / UC)
  +- Storage extension -> UCCatalogAttach -> UCCatalog

UCCatalog <- DuckDB Catalog interface
  +- UCSchemaSet -> UCSchemaEntry (lazy-loaded via REST)
        +- UCTableSet -> UCTableEntry (lazy-loaded via REST)

UCAPI (uc_api.cpp) -- static REST client, Bearer token auth, yyjson parsing
  |- GetSchemas(), GetTables() -- catalog metadata
  +- GetTableCredentials() -- temporary S3 credential vending (POST)

UCTableEntry::GetScanFunction() -- query execution path:
  1. Delegates to internal delta catalog for scan function
  2. Requests temp S3 credentials via UCAPI
  3. Injects scoped S3 secret into SecretManager (TEMPORARY, REPLACE_ON_CONFLICT)
  4. Supports time-travel queries via version-aware lookups
```

**Key patterns**: Lazy loading (entries loaded on first access via `is_loaded` flag), thread safety (`mutex` + `lock_guard`), materialized views treated as DELTA via `spark.internal.pipelines.backing_table_path` property extraction, delta catalog delegation for scan functions.

The Delta extension is a **Git dependency** (NOT a submodule) fetched at build time via `extension_config.cmake`. The `httpfs` extension is auto-loaded at runtime in `uc_api.cpp`.

## Key Conventions

- Use `make_uniq<T>()` -- NOT `std::make_unique` (DuckDB's allocator)
- Use `duckdb::string` -- NOT `std::string`
- All code in `namespace duckdb { }`
- Headers use `#pragma once`
- Functions: PascalCase (`GetTableCredentials`). Variables: snake_case (`table_id`)
- Classes prefixed with `UC` (`UCCatalog`, `UCTableEntry`, `UCSchemaSet`)
- Files: lowercase_underscore (`uc_catalog.cpp`)
- JSON parsing: `duckdb_yyjson::` namespace (`yyjson_obj_get`, `yyjson_get_str`)
- HTTP: `HTTPUtil::Get(*db)` with `GetRequestInfo`/`PostRequestInfo`
- Errors: `BinderException`, `IOException`, `InvalidInputException`, `NotImplementedException`
- Formatting: run `make format` -- do NOT manually fix style issues

## Warnings & Pitfalls

IMPORTANT: These are verified non-obvious issues that will cause real mistakes.

1. **`tests/` is gitignored** -- Contains Python integration tests with embedded credentials. The tracked test files are in `test/sql/`. Never commit to `tests/`.

2. **Copy-paste artifact in `uc_api.cpp`** -- Error message says "iceberg extension" instead of "unity_catalog". Known issue, not a functional bug.

3. **Deprecated aliases must keep working** -- `uc_catalog` (TYPE) and `uc` (secret type) are deprecated aliases for `unity_catalog`. Both are tested in `test/sql/databricks/aliases.test`.

4. **OSS Unity Catalog has no default schema endpoint** -- `GetDefaultSchema()` fails against OSS UC servers. Tests must pass `DEFAULT_SCHEMA` in the ATTACH statement.

5. **Credential injection is scoped** -- Temp S3 secrets use `TEMPORARY` persist type and `REPLACE_ON_CONFLICT`, scoped to the table's `storage_location` path.

6. **Submodules must match DuckDB version exactly** -- Both `duckdb` and `extension-ci-tools` submodules must be pinned to the same version (currently v1.5.0). See @docs/UPDATING.md for the update process.

7. **Delta extension is NOT a submodule** -- It's fetched via Git URL in `extension_config.cmake`. Don't look for it in `.gitmodules`.

8. **Windows excluded across all CI** -- Due to Rust/OpenSSL cross-compilation issues. WASM also excluded.

9. **`->>` does NOT work on VARIANT type** -- The `->>` operator is a JSON extension function (alias for `json_extract_string`). It only supports VARCHAR/JSON input, NOT VARIANT. Use bracket notation `column['key']` or `variant_extract(column, 'key')` for VARIANT columns.

10. **Parquet variant patch required for Databricks** -- Without the patch in `scripts/patch_parquet_variant.sh`, Databricks variant columns show raw binary. See "Required Patches" section above. Must re-apply after `git submodule update`.

## Custom Enhancements (ported from v1.4.4)

These enhancements are NOT in the upstream `duckdb/unity_catalog` repository:

1. **Enhanced error reporting** -- Credential vending failures include parsed `error_code` and `message` from API response body
2. **TIMESTAMP_NTZ support** -- Maps `timestamp_ntz` type to `LogicalType::TIMESTAMP`
3. **VARIANT type support** -- Native VARIANT type with `variant_legacy_encoding` setting for Databricks format (see "Required Patches" below)
4. **Materialized view support** -- Extracts backing table path from `spark.internal.pipelines.backing_table_path` property
5. **Credential operation READ** -- Uses conservative `READ` instead of `READ_WRITE` for credential requests

## Required Patches (apply after submodule init)

The DuckDB submodule's Parquet reader must be patched to support Databricks legacy variant format. **This is required for VARIANT type support.**

### Why

Databricks/Spark writes variant columns as `STRUCT(value BLOB, metadata BLOB)` in Parquet **without** the `logicalType.VARIANT` annotation. DuckDB v1.5.0 only detects variant via annotation, so without this patch, Databricks variant data appears as raw binary blobs.

### How to apply

```bash
./scripts/patch_parquet_variant.sh          # Apply the patch
./scripts/patch_parquet_variant.sh --check  # Check if patch is needed
./scripts/patch_parquet_variant.sh --reverse # Reverse the patch
```

**When to re-apply:** After any `git submodule update` on the `duckdb` submodule.

### What the patch does

1. **`duckdb/extension/parquet/parquet_reader.cpp`**: Adds `IsVariantType()` structural detection function + reads `variant_legacy_encoding` setting to gate it. When the setting is true and a struct with "metadata" + "value" BYTE_ARRAY children is found, it triggers the existing `VariantColumnReader` decoder.

2. **`src/unity_catalog_extension.cpp`** (committed, not patched): Registers `variant_legacy_encoding` as a BOOLEAN extension option (default: false).

### Usage

```sql
SET variant_legacy_encoding = true;
-- Then query normally. Use bracket notation for field extraction:
SELECT after['dealerName'] FROM catalog.schema.variant_table;
-- Do NOT use ->> (requires JSON extension, does not support VARIANT type)
```

### Patch file

`scripts/parquet_variant_legacy.patch` -- generated from the diff, applied by the script above.

## Git & CI

- **Commit messages**: Imperative mood, short subject ("Add feature", "Fix bug", "Enable platform")
- **Branches**: `main` (development), `v1.5.0` (stable pinned release), `v1.4.4` (previous release)
- **Version bumps**: "bump to v\<version\>"

| Workflow | Trigger | What it does |
|---|---|---|
| `BuildV150WithArtifacts.yml` | Push/PR to v1.5.0 | Multi-platform build + artifact storage |
| `LocalTesting.yml` | Push/PR (any) | OSS UC server tests on Ubuntu (no credentials) |
| `CloudTesting.yml` | Push to main | Databricks cloud tests (1Password credentials) |
| `MainDistributionPipeline.yml` | Push to main, tags | Extension distribution pipeline |

CI credentials managed via **1Password** (`op://testing-rw/databricks_free/`).

## References

- @README.md -- Extension overview and basic usage
- @README_V150.md -- v1.5.0 branch guide, platforms, installation
- @docs/UPDATING.md -- How to update DuckDB/extension-ci-tools versions
