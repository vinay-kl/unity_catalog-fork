# Unity Catalog Extension - v1.5.4 Branch

This branch is specifically configured to build the Unity Catalog extension compatible with **DuckDB v1.5.4**.

## Branch Information

- **DuckDB Version:** v1.5.4
- **DuckDB Submodule Commit:** `08e34c447b` (tagged as v1.5.4)
- **Extension CI Tools Version:** v1.5.4 (commit `b777c70d`)
- **Branch Created:** 2026-07-02
- **Based On:** Upstream `duckdb/unity_catalog` main + custom enhancements

## What's Different in This Branch?

This branch combines the latest upstream `duckdb/unity_catalog` code (including time travel support, catalog set abstractions, and delta catalog delegation) with custom enhancements:

1. **Submodules are pinned** to exact commits compatible with v1.5.4
2. **CI workflow** uses v1.5.4 of extension-ci-tools
3. **Build artifacts** are automatically generated for easy download
4. **Custom enhancements** ported from v1.4.4:
   - Enhanced error reporting for credential vending
   - TIMESTAMP_NTZ type support
   - VARIANT type dual-mode handling
   - Materialized view support (backing table path extraction)
   - Conservative credential operation (READ)

## Supported Platforms

The following platforms are built and available as artifacts:

| Platform | Architecture | Artifact Name |
|----------|--------------|---------------|
| Linux | x86_64 | `unity_catalog-v1.5.4-extension-linux_amd64` |
| Linux | ARM64 | `unity_catalog-v1.5.4-extension-linux_arm64` |
| macOS | x86_64 (Intel) | `unity_catalog-v1.5.4-extension-osx_amd64` |
| macOS | ARM64 (Apple Silicon) | `unity_catalog-v1.5.4-extension-osx_arm64` |

**Note:** Windows builds are currently excluded due to build complexity with Rust/OpenSSL dependencies.

## How to Get Pre-built Binaries

### Option 1: Download from GitHub Actions (Recommended)

1. Go to the [Actions tab](../../actions/workflows/BuildV154WithArtifacts.yml)
2. Click on the latest successful workflow run
3. Scroll down to the **Artifacts** section
4. Download the artifact for your platform
5. Extract the ZIP file to get the `.duckdb_extension` file

### Option 2: Build Locally

```bash
# Clone the repository
git clone https://github.com/vinay-kl/unity_catalog-fork.git
cd unity_catalog-fork

# Checkout the v1.5.4 branch
git checkout v1.5.4

# Initialize submodules
git submodule update --init --recursive

# Build the extension
make release

# The extension will be in: build/release/extension/unity_catalog/unity_catalog.duckdb_extension
```

## Installation

### Method 1: Place in Extensions Directory

Copy the `.duckdb_extension` file to your DuckDB extensions directory:

**Linux/macOS:**
```bash
mkdir -p ~/.duckdb/extensions/v1.5.4/linux_amd64  # or linux_arm64, osx_amd64, osx_arm64
cp unity_catalog.duckdb_extension ~/.duckdb/extensions/v1.5.4/<platform>/
```

### Method 2: Load Directly from File

```sql
LOAD '/path/to/unity_catalog.duckdb_extension';
```

### Method 3: Auto-install (if extension repository is configured)

```sql
INSTALL unity_catalog;
LOAD unity_catalog;
```

## Usage Example

```sql
-- Load required extensions
INSTALL delta;
LOAD delta;
LOAD unity_catalog;

-- Configure Unity Catalog connection
CREATE SECRET (
    TYPE UNITY_CATALOG,
    TOKEN 'your_token',
    ENDPOINT 'your_endpoint',
    AWS_REGION 'your_region'
);

-- Attach catalog and query
ATTACH 'catalog_name' AS catalog_name (TYPE UNITY_CATALOG);
SHOW ALL TABLES;
SELECT * FROM catalog_name.schema_name.table_name;
```

## Workflow Details

This branch includes a dedicated workflow file: `.github/workflows/BuildV154WithArtifacts.yml`

**Triggers:**
- Push to `v1.5.4` branch
- Pull requests targeting `v1.5.4` branch
- Manual trigger via `workflow_dispatch`

**What it does:**
1. Builds the extension for all supported platforms
2. Runs tests to ensure compatibility
3. Uploads artifacts to GitHub Actions (retained for 90 days)
4. Creates a detailed summary with download instructions

## Compatibility Notes

- These binaries are built **specifically for DuckDB v1.5.4**
- Using these binaries with other DuckDB versions may cause compatibility issues
- For other DuckDB versions, check out the corresponding branch or commit

## License

This extension follows the same license as the main Unity Catalog extension repository.

## Support

For issues specific to this v1.5.4 build:
- Check the [Actions tab](../../actions) for build logs
- Review the [main repository](https://github.com/duckdb/unity_catalog) for general issues
- Ensure you're using DuckDB v1.5.4
