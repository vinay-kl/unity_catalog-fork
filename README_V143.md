# Unity Catalog Extension - v1.4.3 Branch

This branch is specifically configured to build the Unity Catalog extension compatible with **DuckDB v1.4.3**.

## Branch Information

- **DuckDB Version:** v1.4.3
- **DuckDB Submodule Commit:** `d1dc88f950` (tagged as v1.4.3)
- **Extension CI Tools Version:** v1.4.3 (commit `af154d2`)
- **Branch Created:** 2026-02-10

## What's Different in This Branch?

This branch is pinned to a specific state of the Unity Catalog extension that is guaranteed to work with DuckDB v1.4.3:

1. **Submodules are pinned** to exact commits compatible with v1.4.3
2. **CI workflow** uses v1.4.3 of extension-ci-tools
3. **Build artifacts** are automatically generated for easy download

## Supported Platforms

The following platforms are built and available as artifacts:

| Platform | Architecture | Artifact Name |
|----------|--------------|---------------|
| Linux | x86_64 | `unity_catalog-v1.4.3-extension-linux_amd64` |
| Linux | ARM64 | `unity_catalog-v1.4.3-extension-linux_arm64` |
| macOS | x86_64 (Intel) | `unity_catalog-v1.4.3-extension-osx_amd64` |
| macOS | ARM64 (Apple Silicon) | `unity_catalog-v1.4.3-extension-osx_arm64` |

**Note:** Windows builds are currently excluded due to build complexity with Rust/OpenSSL dependencies.

## How to Get Pre-built Binaries

### Option 1: Download from GitHub Actions (Recommended)

1. Go to the [Actions tab](../../actions/workflows/BuildV143WithArtifacts.yml)
2. Click on the latest successful workflow run
3. Scroll down to the **Artifacts** section
4. Download the artifact for your platform
5. Extract the ZIP file to get the `.duckdb_extension` file

### Option 2: Build Locally

```bash
# Clone the repository
git clone https://github.com/vinay-kl/unity_catalog-fork.git
cd unity_catalog-fork

# Checkout the v1.4.3 branch
git checkout v1.4.3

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
mkdir -p ~/.duckdb/extensions/v1.4.3/linux_amd64  # or linux_arm64, osx_amd64, osx_arm64
cp unity_catalog.duckdb_extension ~/.duckdb/extensions/v1.4.3/<platform>/
```

**Windows:**
```powershell
mkdir %USERPROFILE%\.duckdb\extensions\v1.4.3\<platform>
copy unity_catalog.duckdb_extension %USERPROFILE%\.duckdb\extensions\v1.4.3\<platform>\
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

This branch includes a dedicated workflow file: `.github/workflows/BuildV143WithArtifacts.yml`

**Triggers:**
- Push to `v1.4.3` branch
- Pull requests targeting `v1.4.3` branch
- Manual trigger via `workflow_dispatch`

**What it does:**
1. Builds the extension for all supported platforms
2. Runs tests to ensure compatibility
3. Uploads artifacts to GitHub Actions (retained for 90 days)
4. Creates a detailed summary with download instructions

## Compatibility Notes

- These binaries are built **specifically for DuckDB v1.4.3**
- Using these binaries with other DuckDB versions may cause compatibility issues
- For other DuckDB versions, check out the corresponding branch or commit

## Finding Compatible Commits for Other DuckDB Versions

To find the Unity Catalog commit compatible with a different DuckDB version:

```bash
# Search for version bump commits
git log --oneline --all | grep "bump to v"

# Example output:
# 777116c bump to v1.4.3
# ffba874 bump to v1.4.2
# 1b76905 bump to v1.4.1
```

Then checkout that commit and create a branch:

```bash
git checkout -b v1.4.2 ffba874
git submodule update --init --recursive
```

## Contributing

If you want to contribute to this branch:

1. Make sure your changes are compatible with DuckDB v1.4.3
2. Test locally before pushing
3. Create a pull request targeting the `v1.4.3` branch

## License

This extension follows the same license as the main Unity Catalog extension repository.

## Support

For issues specific to this v1.4.3 build:
- Check the [Actions tab](../../actions) for build logs
- Review the [main repository](https://github.com/duckdb/unity_catalog) for general issues
- Ensure you're using DuckDB v1.4.3

