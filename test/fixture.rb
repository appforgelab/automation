# frozen_string_literal: true

require "digest"
require "fileutils"
require "open3"
require "tmpdir"

# A private offline registry with two overlapping bumps. Updating widget to
# 1.1.0 requires generator 1.1.0, which in turn requires a new parser.
module Fixture
  def setup
    @tmp = Dir.mktmpdir
    @repo = File.join(@tmp, "repo")
    @cache = File.join(@tmp, "cache")
    @original_cache = ENV["PUB_CACHE"]
    ENV["PUB_CACHE"] = @cache
    FileUtils.mkdir_p(File.join(@repo, "app"))
    FileUtils.mkdir_p(File.join(@repo, "shared"))
    git("init", "-q")
    git("config", "user.name", "Fixture")
    git("config", "user.email", "fixture@example.com")
    %w[1.0.0 1.1.0].each do |version|
      package("parser", version)
      package("generator", version, "parser: #{version}")
      package("widget", version, "generator: ^#{version}")
    end
    package("widget", "1.2.0", "generator: ^1.1.0")
    write("shared/pubspec.yaml", header("shared"))
    write("app/pubspec.yaml", manifest(widget: "1.0.0", generator: "1.0.0"))
    solve
    write("app/pubspec.yaml", manifest)
    @start = commit
  end

  def teardown
    ENV["PUB_CACHE"] = @original_cache
    FileUtils.remove_entry(@tmp)
  end

  def package(name, version, dependency = nil)
    id = "#{name}-#{version}"
    dir = File.join(@cache, "hosted/pub.dev", id)
    hashes = File.join(@cache, "hosted-hashes/pub.dev")
    FileUtils.mkdir_p([dir, hashes])
    text = header(name, version)
    text += "dependencies:\n  #{dependency}\n" if dependency
    File.write(File.join(dir, "pubspec.yaml"), text)
    File.write(File.join(hashes, "#{id}.sha256"), Digest::SHA256.hexdigest(text))
  end

  def header(name, version = "1.0.0")
    "name: #{name}\nversion: #{version}\nenvironment:\n  sdk: '^3.5.0'\n"
  end

  def manifest(widget: "^1.0.0", generator: "^1.0.0")
    header("sample") + <<~YAML
      dependencies:
        shared:
          path: ../shared
        widget: #{widget} # keep this comment
      dev_dependencies:
        generator: '#{generator}'
    YAML
  end

  def write(path, data)
    File.write(File.join(@repo, path), data)
  end

  def run_command(*args, dir: @repo)
    out, err, status = Open3.capture3(*args, chdir: dir)
    raise "#{args.first}: #{err} #{out}" unless status.success?

    out.strip
  end

  def solve
    run_command("dart", "pub", "get", "--offline", dir: File.join(@repo, "app"))
  end

  def git(*args)
    run_command("git", *args)
  end

  def commit
    git("add", "**/pubspec.yaml", "**/pubspec.lock")
    git("commit", "-qm", "fixture", "--no-gpg-sign", "--no-verify")
    git("rev-parse", "HEAD")
  end
end
