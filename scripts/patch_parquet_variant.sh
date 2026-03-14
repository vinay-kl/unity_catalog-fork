#!/bin/bash
# Patch DuckDB Parquet reader to restore structural detection of Databricks legacy variant format.
# Run this after 'git submodule update --init' or whenever the duckdb submodule is refreshed.
#
# What it does:
#   - Adds IsVariantType() function for structural detection of STRUCT(value BLOB, metadata BLOB)
#   - Adds variant_legacy_encoding setting check to enable structural detection
#
# Usage: ./scripts/patch_parquet_variant.sh [--check | --reverse]

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PATCH_FILE="$REPO_ROOT/scripts/parquet_variant_legacy.patch"
TARGET_DIR="$REPO_ROOT/duckdb"

if [[ ! -f "$PATCH_FILE" ]]; then
    echo "ERROR: Patch file not found: $PATCH_FILE"
    exit 1
fi

if [[ ! -d "$TARGET_DIR" ]]; then
    echo "ERROR: DuckDB submodule not found: $TARGET_DIR"
    echo "Run 'git submodule update --init' first."
    exit 1
fi

case "${1:-apply}" in
    --check)
        if git -C "$TARGET_DIR" apply --check "$PATCH_FILE" 2>/dev/null; then
            echo "Patch can be applied cleanly."
        else
            echo "Patch already applied or conflicts detected."
        fi
        ;;
    --reverse)
        git -C "$TARGET_DIR" apply --reverse "$PATCH_FILE"
        echo "Patch reversed successfully."
        ;;
    apply|"")
        if git -C "$TARGET_DIR" apply --check "$PATCH_FILE" 2>/dev/null; then
            git -C "$TARGET_DIR" apply "$PATCH_FILE"
            echo "Patch applied successfully."
        else
            echo "Patch already applied (or conflicts). Skipping."
        fi
        ;;
    *)
        echo "Usage: $0 [--check | --reverse | apply]"
        exit 1
        ;;
esac
