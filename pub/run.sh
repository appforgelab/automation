#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
test -x "$here/hooks/pre-commit"
export RENOVATE_CONFIG_FILE="$here/config.cjs"
work=$(mktemp -d "$RUNNER_TEMP/pub.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"

# Scope hooks to Renovate's private clone, not the runner or caller checkout.
export HOME="$work/home" RENOVATE_BASE_DIR="$work/base" RENOVATE_CACHE_DIR="$work/cache"
mkdir "$HOME"
git config --global core.hooksPath "$here/hooks"

# Renovate lowercases LOG_FILE. Keep the relative name lowercase and never
# print the raw records: debug output can contain entire private files.
export LOG_FILE=renovate.jsonl
"$RUNNER_TEMP/tools/node_modules/.bin/renovate" --platform=github "$@" "$GITHUB_REPOSITORY"
jq -es '
  # Renovate can report a rejected commit as a warning and still finish.
  if any(.[]; .level >= 50 or .msg == "Failed to update lock file" or
      .msg == "artifactErrors" or .msg == "Package lookup failures" or
      (.msg | startswith("Error updating branch")))
  then error("Renovate reported errors")
  elif any(.[]; .msg == "Repository finished" and .result == "done") | not
  then error("Renovate did not complete the repository")
  else
    {
      packages: [.[] | select(.msg == "packageFiles with updates") | .config.pub[]? |
        {packageFile, updates: [.deps[] | . as $dep | .updates[]? |
          {name: $dep.depName, from: $dep.currentValue, to: .newValue}]}],
      preview: [.[] | select(.files and (.msg | startswith("DRY-RUN: Would commit files to branch "))) |
        {branchName, paths: [.files[].path]}]
    }
  end
' "$LOG_FILE"
