# AppForgeLab automation

Shared tools, GitHub Actions, and reusable workflows for AppForgeLab projects.

Keep project-specific configuration and credentials in the consuming repository.

## Renovate for Pub

Call the workflow from the consumer's default branch on GitHub.com. Pin it to
a reviewed commit and set the repository variable `FLUTTER_VERSION` to an exact
stable release (including for Dart-only repositories). The workflow uses
Blacksmith's `blacksmith-2vcpu-ubuntu-2204` runner.

```yaml
name: Pub updates
on:
  workflow_dispatch:
    inputs:
      live:
        type: boolean
        default: false
      maintenance:
        type: boolean
        default: false
  schedule:
    - cron: "17 4 * * 1"

permissions:
  contents: read
  pull-requests: read
  issues: read

jobs:
  pub:
    uses: appforgelab/automation/.github/workflows/renovate-pub.yaml@<FULL_COMMIT_SHA>
    with:
      flutter-version: ${{ vars.FLUTTER_VERSION }}
      live: ${{ github.event_name == 'schedule' || inputs.live }}
      maintenance: ${{ inputs.maintenance || false }}
    secrets:
      RENOVATE_PRIVATE_KEY: ${{ secrets.RENOVATE_PRIVATE_KEY }}
```

Manual runs default to a read-only full preview using the caller's GitHub
token. The example schedule **writes PRs**; omit it until live setup is ready.
Only scheduled and manually dispatched runs can write.

For live runs, install a GitHub App on the consumer with contents and pull
requests **write**, and issues, checks and commit statuses **read**. In that
repository, restrict the `renovate-live` environment to the default branch and
set its `RENOVATE_CLIENT_ID` variable and `RENOVATE_PRIVATE_KEY` secret. Keep
the key only in that environment and pass it by name as shown above, not via
`secrets: inherit`. Preview-only callers can omit the `secrets` block.
The live job mints a token for the caller only. Keep secrets out of CI jobs
that execute code from bot PRs.

Renovate discovers Dart and Flutter projects automatically. Use checked-in
`pubspec.lock` files and keep relative path dependencies inside the repository.
The shared policy ignores repository Renovate config, updates direct packages
(including dev dependencies), groups Drift and FlutterFire separately and
leaves SDK constraints alone. It refreshes behind-base PRs on reruns, never
automerges and owns only `renovate/pub/` and `renovate/pub-lock/` branches.
Disable other Pub updaters before enabling scheduled writes.

After direct updates land, dispatch with `maintenance: true` for a separate
lockfile refresh. Before a live commit, a Git hook allows only edits to tracked
Pub files and checks every staged project lock with `dart pub get --enforce-lockfile`
using the bundled SDK. A preview shows proposed files but does not commit or
run the hook.

### Tests

Run `test/pub.sh` with Bash, Git, jq, Python 3, Flutter and its bundled Dart on
`PATH`. The synthetic projects download dependencies from pub.dev.
