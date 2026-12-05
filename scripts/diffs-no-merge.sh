#!/usr/bin/env bash

# Exit on error
set -e

# Check if there are 2 arguments
if [ $# -ne 3 ]; then
    echo "Usage: $0 <base_ref> <head_ref> <folder>"
    exit 1
fi

BASE_REF=$1
HEAD_REF=$2
FOLDER=$3

echo "Finding changes introduced by $HEAD_REF since its merge base with $BASE_REF..."
CHANGED_FILES=$(git diff --name-only --diff-filter=d "$BASE_REF...$HEAD_REF" --)

FILES=$(printf '%s\n' "$CHANGED_FILES" | grep -E "^($FOLDER)/.*/compose\.yml$" || true)
if [ -n "$FILES" ]; then
    echo -e "\nChanged Docker Compose files:"
    echo "$FILES"
fi

# Output the FILES variable in GitHub Actions format
# Convert newlines to comma-separated string for GitHub Actions
FILES_CSV=$(echo "$FILES" | tr '\n' ',' | sed 's/,$//')
echo "changed_files=$FILES_CSV" >>"$GITHUB_OUTPUT"
