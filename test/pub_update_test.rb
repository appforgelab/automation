# frozen_string_literal: true

require "minitest/autorun"
require_relative "fixture"
require_relative "../lib/pub_update"

class PubUpdateTest < Minitest::Test
  include Fixture

  def preview(head, base = @start)
    PubUpdate.preview(repo: @repo, base: base, head: head, offline: true)
  end

  def propose(**constraints)
    git("checkout", "-q", @start)
    write("app/pubspec.yaml", manifest(**constraints))
    commit
  end

  def apply(result)
    git("checkout", "-q", @start)
    result.files.each { |path, bytes| write(path, bytes) }
    commit
  end

  def test_overlapping_updates_in_both_orders
    widget = propose(widget: "^1.1.0")
    generator = propose(generator: "^1.1.0")
    first = preview(widget)
    assert_includes first.diff, "parser:"
    assert_includes first.diff, "1.1.0"
    refute_includes first.diff, "1.2.0"
    assert_equal manifest(widget: "^1.1.0"), first.files["app/pubspec.yaml"]
    assert_equal "", git("status", "--porcelain", "--untracked-files=no")
    assert_equal generator, git("rev-parse", "HEAD")

    base = apply(first)
    assert_empty preview(widget, base).diff
    left = preview(generator, base)
    refute_includes left.diff, "pubspec.lock"
    right = preview(widget, apply(preview(generator)))
    assert_equal left.files, right.files
    assert_equal manifest(widget: "^1.1.0", generator: "^1.1.0"), left.files["app/pubspec.yaml"]
  end

  def test_exact_version_at_root_and_cli_dry_run
    git("mv", "app/pubspec.yaml", "pubspec.yaml")
    git("mv", "app/pubspec.lock", "pubspec.lock")
    write("pubspec.yaml", manifest(widget: "1.0.0").sub("../shared", "shared"))
    run_command("dart", "pub", "get", "--offline")
    git("add", "-u")
    git("commit", "-qm", "move to root", "--no-gpg-sign", "--no-verify")
    base = git("rev-parse", "HEAD")
    write("pubspec.yaml", manifest(widget: "1.1.0").sub("../shared", "shared"))
    git("commit", "-qam", "bump", "--no-gpg-sign", "--no-verify")
    cli = File.expand_path("../bin/regenerate-pub", __dir__)
    diff = run_command("ruby", cli, "--offline", "--base", base, "--head", "HEAD")
    assert_includes diff, "+  widget: 1.1.0"
    assert_includes diff, "pubspec.lock"
    refute_includes diff, "1.2.0"
  end

  def test_invalid_pr_lockfile_is_not_used_as_solver_input
    write("app/pubspec.yaml", manifest(generator: "^1.1.0"))
    write("app/pubspec.lock", "stale and unusable")
    assert_includes preview(commit).diff, "+  generator: '^1.1.0'"
  end

  def test_solver_error_and_changed_base_constraints
    head = propose(widget: "^9.0.0")
    assert_match(/pub get/, assert_raises(PubUpdate::Error) { preview(head) }.message)
    other = propose(widget: "^1.2.0")
    assert_match(/constraint changed/, assert_raises(PubUpdate::Error) { preview(head, other) }.message)
  end

  def test_empty_dependency_sections_in_root_and_local_package
    empty_dev = manifest.sub("  generator: '^1.0.0'", "  # no dev dependencies")
    write("app/pubspec.yaml", empty_dev)
    write("shared/pubspec.yaml", header("shared") + "dependencies:\n")
    solve
    base = commit
    updated = empty_dev.sub("widget: ^1.0.0", "widget: ^1.1.0")
    write("app/pubspec.yaml", updated)
    assert_equal updated, preview(commit, base).files.fetch("app/pubspec.yaml")
  end

  def test_locked_build_is_newer_than_plain_release_but_older_than_next_minor
    package("widget", "1.1.0+1", "generator: ^1.1.0")
    write("app/pubspec.yaml", manifest(widget: "1.1.0+1"))
    solve
    write("app/pubspec.yaml", manifest)
    base = commit

    error = assert_raises(PubUpdate::Error) { preview(propose(widget: "^1.1.0"), base) }
    assert_match(/downgrade/, error.message)
    result = preview(propose(widget: "^1.2.0"), base)
    lock = YAML.safe_load(result.files.fetch("app/pubspec.lock"))
    assert_equal "1.2.0", lock.dig("packages", "widget", "version")
  end

  def test_refuses_to_downgrade_a_newer_locked_version
    head = propose(widget: "^1.1.0")
    git("checkout", "-q", @start)
    write("app/pubspec.yaml", manifest(widget: "1.2.0"))
    solve
    write("app/pubspec.yaml", manifest)
    assert_match(/downgrade/, assert_raises(PubUpdate::Error) { preview(head, commit) }.message)
  end

  def test_rejects_a_symlink_in_place_of_the_proposed_lock
    write("app/pubspec.yaml", manifest(widget: "^1.1.0"))
    File.unlink(File.join(@repo, "app/pubspec.lock"))
    File.symlink("../shared/pubspec.yaml", File.join(@repo, "app/pubspec.lock"))
    assert_raises(PubUpdate::Error) { preview(commit) }
  end

  def test_flutter_with_real_sdk
    skip "Set FLUTTER_ROOT for the online Flutter integration test" unless ENV["FLUTTER_ROOT"]

    flutter = header("sample") + <<~YAML
      dependencies:
        flutter:
          sdk: flutter
        clock: 1.1.1
    YAML
    write("app/pubspec.yaml", flutter)
    run_command("dart", "pub", "get", dir: File.join(@repo, "app"))
    base = commit
    write("app/pubspec.yaml", flutter.sub("clock: 1.1.1", "clock: ^1.1.2"))
    result = PubUpdate.preview(repo: @repo, base: base, head: commit)
    lock = YAML.safe_load(result.files.fetch("app/pubspec.lock"))
    assert_equal "1.1.2", lock.dig("packages", "clock", "version")
    assert_equal "sdk", lock.dig("packages", "flutter", "source")
  end

  def test_refuses_path_escape_and_symlinks
    write("app/pubspec.yaml", manifest.sub("../shared", "../../outside"))
    base = commit
    write("app/pubspec.yaml", manifest(widget: "^1.1.0").sub("../shared", "../../outside"))
    assert_raises(PubUpdate::Error) { preview(commit, base) }
    File.unlink(File.join(@repo, "app/pubspec.yaml"))
    File.symlink("../shared/pubspec.yaml", File.join(@repo, "app/pubspec.yaml"))
    assert_raises(PubUpdate::Error) { preview(commit, base) }
  end

  def test_rejects_ambiguous_and_unrelated_changes
    group = propose(widget: "^1.1.0", generator: "^1.1.0")
    assert_raises(PubUpdate::Error) { preview(group) }
    head = propose(widget: "^1.1.0")
    write("extra", "not allowed")
    git("add", "extra")
    assert_raises(PubUpdate::Error) { preview(commit) }
    git("checkout", "-q", head)
    write("app/pubspec.yaml", manifest(widget: "^1.1.0") + "dependencies: {}\n")
    assert_raises(PubUpdate::Error) { preview(commit) }
    git("checkout", "-q", @start)
    write("app/pubspec.lock", "only lock")
    assert_raises(PubUpdate::Error) { preview(commit) }
  end
end
