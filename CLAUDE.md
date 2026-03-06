# DuckDB Unity Catalog Extension

DuckDB extension (C++17) that connects DuckDB to Databricks Unity Catalog, enabling discovery and scanning of Delta Tables via the UC REST API. The extension implements DuckDB's catalog interface so attached UC catalogs appear as native DuckDB catalogs.

- **Status**: Experimental / proof-of-concept. Many write operations throw `NotImplementedException`.
- **Current branch**: `v1.4.4` (pinned to DuckDB v1.4.4). `main` tracks upstream development.
- **Platforms**: linux_amd64, linux_arm64, osx_amd64, osx_arm64. **Windows is NOT supported.**

## Build & Test

```bash
make pull              # Initialize/update git submodules (required before first build)
make release           # Release build (CMake + Ninja → build/release/)
make debug             # Debug build (→ build/debug/)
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

### Write Tests (Databricks)

```bash
export DATABRICKS_WRITE_TEST_CATALOG=duckdb_write_testing
export DATABRICKS_WRITE_TEST_SCHEMA=test_schema_<random_string>
make write_tests_prepare    # Creates Python venv, copies test data
make write_tests_run        # Runs write test suite
make write_tests_cleanup    # Drops remote test schema
```

## Architecture

```
Extension Load (unity_catalog_extension.cpp)
  ├── Secret registration (TYPE UNITY_CATALOG / UC)
  └── Storage extension → UCCatalogAttach → UCCatalog

UCCatalog ← DuckDB Catalog interface
  └── UCSchemaSet → UCSchemaEntry (lazy-loaded via REST)
        └── UCTableSet → UCTableEntry (lazy-loaded via REST)

UCAPI (uc_api.cpp) — static REST client, Bearer token auth, yyjson parsing
  ├── GetSchemas(), GetTables() — catalog metadata
  └── GetTableCredentials() — temporary S3 credential vending (POST)

UCTableEntry::GetScanFunction() — query execution path:
  1. Looks up delta_scan from DuckDB system catalog
  2. Requests temp S3 credentials via UCAPI
  3. Injects scoped S3 secret into SecretManager (TEMPORARY, REPLACE_ON_CONFLICT)
  4. Binds delta_scan with the table's storage_location
```

**Key patterns**: Lazy loading (entries loaded on first access via `is_loaded` flag), thread safety (`mutex` + `lock_guard`), materialized views treated as DELTA via `spark.internal.pipelines.backing_table_path` property extraction.

The Delta extension is a **Git dependency** (NOT a submodule) fetched at build time via `extension_config.cmake`. The `httpfs` extension is auto-loaded at runtime in `uc_api.cpp`.

## Key Conventions

- Use `make_uniq<T>()` — NOT `std::make_unique` (DuckDB's allocator)
- Use `duckdb::string` — NOT `std::string`
- All code in `namespace duckdb { }`
- Headers use `#pragma once`
- Functions: PascalCase (`GetTableCredentials`). Variables: snake_case (`table_id`)
- Classes prefixed with `UC` (`UCCatalog`, `UCTableEntry`, `UCSchemaSet`)
- Files: lowercase_underscore (`uc_catalog.cpp`)
- JSON parsing: `duckdb_yyjson::` namespace (`yyjson_obj_get`, `yyjson_get_str`)
- HTTP: `HTTPUtil::Get(*db)` with `GetRequestInfo`/`PostRequestInfo`
- Errors: `BinderException`, `IOException`, `InvalidInputException`, `NotImplementedException`
- Formatting: run `make format` — do NOT manually fix style issues

## Warnings & Pitfalls

IMPORTANT: These are verified non-obvious issues that will cause real mistakes.

1. **`tests/` is gitignored** — Contains Python integration tests with embedded credentials. The tracked test files are in `test/sql/`. Never commit to `tests/`.

2. **Python 3.12 is NOT supported** for write test prep — `databricks-connect==17.2.*` is incompatible. The Makefile fast-fails on 3.12.

3. **Copy-paste artifact in `uc_api.cpp:29`** — Error message says "iceberg extension" instead of "unity_catalog". Known issue, not a functional bug.

4. **Copy-paste artifact in `uc_utils.hpp:4`** — Header banner says `mysql_utils.hpp`. Known issue.

5. **Deprecated aliases must keep working** — `uc_catalog` (TYPE) and `uc` (secret type) are deprecated aliases for `unity_catalog`. Both are tested in `test/sql/databricks/aliases.test`.

6. **OSS Unity Catalog has no default schema endpoint** — `GetDefaultSchema()` fails against OSS UC servers. Tests must pass `DEFAULT_SCHEMA` in the ATTACH statement.

7. **Credential injection is scoped** — Temp S3 secrets use `TEMPORARY` persist type and `REPLACE_ON_CONFLICT`, scoped to the table's `storage_location` path.

8. **Submodules must match DuckDB version exactly** — Both `duckdb` and `extension-ci-tools` submodules must be pinned to the same version (currently v1.4.4). See @docs/UPDATING.md for the update process.

9. **Delta extension is NOT a submodule** — It's fetched via Git URL in `extension_config.cmake`. Don't look for it in `.gitmodules`.

10. **Windows excluded across all CI** — Due to Rust/OpenSSL cross-compilation issues. WASM also excluded.

## Git & CI

- **Commit messages**: Imperative mood, short subject ("Add feature", "Fix bug", "Enable platform")
- **Branches**: `main` (development), `v1.4.4` (stable pinned release)
- **Version bumps**: "bump to v\<version\>"

| Workflow | Trigger | What it does |
|---|---|---|
| `BuildV144WithArtifacts.yml` | Push/PR to v1.4.4 | Multi-platform build + artifact storage |
| `LocalTesting.yml` | Push/PR (any) | OSS UC server tests on Ubuntu (no credentials) |
| `CloudTesting.yml` | Push to main | Databricks cloud tests (1Password credentials) |
| `MainDistributionPipeline.yml` | Push to main, tags | Extension distribution pipeline |

CI credentials managed via **1Password** (`op://testing-rw/databricks_free/`).

## References

- @README.md — Extension overview and basic usage
- @README_V144.md — v1.4.4 branch guide, platforms, installation
- @docs/UPDATING.md — How to update DuckDB/extension-ci-tools versions
