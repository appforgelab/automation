#!/usr/bin/env bash
set -euo pipefail

pub=$(cd "$(dirname "$0")/../pub" && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cd "$temp"

reject() {
  if "$@" >output 2>&1; then
    echo "Unexpected success: $*" >&2
    exit 1
  fi
}

# Build a real Flutter app with a sibling Dart package and independent locks.
git init -q -b main
mkdir client library
cat > library/pubspec.yaml <<'YAML'
name: local_library
environment:
  sdk: ^3.4.0
dependencies:
  path: ^1.9.0
YAML
cat > client/pubspec.yaml <<'YAML'
name: client
environment:
  sdk: ^3.4.0
dependencies:
  flutter:
    sdk: flutter
  local_library:
    path: ../library
  crypto: 3.0.6
YAML
(cd library && dart pub get >/dev/null)
(cd client && flutter pub get >/dev/null)
git add client/pubspec.* library/pubspec.*
git -c core.hooksPath=/dev/null -c user.name=Example -c user.email=test@example.invalid \
  commit -qm fixture --no-gpg-sign
git config core.hooksPath "$pub/hooks"

# A correct worktree must not mask an invalid index.
sed 's/crypto: 3.0.6/crypto: 3.0.7/' client/pubspec.yaml >updated
mv updated client/pubspec.yaml
git add client/pubspec.yaml
(cd client && flutter pub get >/dev/null)
reject git hook run pre-commit
grep -q 'Pub verification failed for client/pubspec.lock' output
git add client/pubspec.lock
git hook run pre-commit

touch unrelated
git add unrelated
reject git hook run pre-commit
grep -q 'Only edits' output
git restore --staged unrelated
rm library/pubspec.lock
ln -s ../client/pubspec.lock library/pubspec.lock
git add library/pubspec.lock
reject git hook run pre-commit
grep -q 'Only edits' output

# Exercise the runner without a GitHub token or any publishing capability.
export RUNNER_TEMP="$temp" GITHUB_REPOSITORY=example/project
mkdir -p tools/node_modules/.bin
cat > tools/node_modules/.bin/renovate <<'STUB'
#!/usr/bin/env bash
set -eu
test "$*" = "--platform=github --dry-run=full example/project"
test "$(git config --global core.hooksPath)" = "$(dirname "$RENOVATE_CONFIG_FILE")/hooks"
cat "$RUNNER_TEMP/records" >"$LOG_FILE"
STUB
chmod +x tools/node_modules/.bin/renovate
echo '{"msg":"Repository finished","result":"done"}' >records
"$pub/run.sh" --dry-run=full | jq -e '.preview == []' >/dev/null
echo '{"msg":"DRY-RUN: Would commit files to branch example","files":[{"path":"pubspec.lock","contents":"private"}]}' >>records
"$pub/run.sh" --dry-run=full >summary
jq -e '.preview[0].paths == ["pubspec.lock"]' summary >/dev/null
reject grep -q private summary
for warning in 'Failed to update lock file' 'Error updating branch' 'Package lookup failures'; do
  printf '{"msg":"%s","level":40}\n' "$warning" >records
  echo '{"msg":"Repository finished","result":"done"}' >>records
  reject "$pub/run.sh" --dry-run=full
done
echo '{"msg":"Repository finished","result":"disabled"}' >records
reject "$pub/run.sh" --dry-run=full
: >records
reject "$pub/run.sh" --dry-run=full
echo "Pub checks passed"
