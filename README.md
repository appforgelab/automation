# AppForgeLab automation

Shared tools, GitHub Actions, and reusable workflows for AppForgeLab projects.

Keep project-specific configuration and credentials in the consuming repository.

## Preview a Dart or Flutter dependency update

Run from this checkout with Ruby 3.3, Git, a unified-diff compatible `diff`,
and the target project's Dart SDK on `PATH`. For Flutter projects, set
`FLUTTER_ROOT` to the Flutter SDK directory and use its bundled Dart.

```sh
bin/regenerate-pub --repo /path/to/local/clone --base origin/main --head origin/dependency-update
```

Both revisions and their common history must already be present locally.
The command prints a diff against the base or `Already satisfied.` and exits
nonzero on failure. It never checks out a revision, edits the source tree,
or publishes anything. Pub can download packages into its cache. Pass
`--offline` to use only cached packages.

The proposal must change one direct pub.dev dependency's exact or caret
constraint to a higher stable version. The new constraint's lower bound is
the target. The solver pins that version temporarily, starting with the
**base** lockfile, then verifies the final constraint with
`dart pub get --enforce-lockfile`. The proposal's lockfile is never solver input.
Relative path dependencies inside the repository are supported; workspaces,
overrides, custom registries and Git dependencies are not.

This is a local dry run, not a PR authorization check. Use a trusted base,
SDK and local clone without write credentials. The tool does not check
GitHub authorship, security advisories or branch ownership.

### Tests

Run `ruby test/pub_update_test.rb` with Ruby 3.3 and Minitest. The Dart
fixtures use an isolated offline Pub cache. Setting `FLUTTER_ROOT` also
runs the Flutter integration test, which downloads packages from pub.dev.
