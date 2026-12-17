# frozen_string_literal: true

require "tmpdir"
require "fileutils"
require_relative "pub_update/manifest"
require_relative "pub_update/repository"

module PubUpdate
  class Error < StandardError; end

  Result = Data.define(:files, :diff)

  def self.preview(repo:, base:, head:, offline: false)
    source = Repository.new(repo)
    base = source.revision(base)
    path, update = source.proposal(base, source.revision(head))
    Dir.mktmpdir("pub-update") do |tmp|
      Solver.new(source, base, tmp, offline).resolve(path, update)
    end
  end

  class Solver
    def initialize(source, base, tmp, offline)
      @source = source
      @base = base
      @tmp = tmp
      @offline = offline
    end

    def resolve(path, update)
      dir = File.dirname(path)
      lock = path.sub(/yaml\z/, "lock")
      original = { path => read(path), lock => read(lock) }
      manifest = Manifest.new(original.fetch(path))
      packages = locked_packages(original.fetch(lock), dir)
      current = hosted_version(packages, update.name)
      # Pub orders a build above the same plain release. Targets are always plain.
      release = current.partition("+").first
      if (Manifest.parts(release) <=> Manifest.parts(update.target)).positive? ||
         (release == update.target && current != release)
        raise Error, "Would downgrade #{update.name}"
      end

      pinned = manifest.replace(update, update.target)
      final = manifest.replace(update, update.after)
      original.each { |name, text| write("before", name, text) }
      copy_manifests(path)
      write("after", lock, original.fetch(lock))
      # A caret alone could select a release newer than the requested bump.
      write("after", path, pinned)
      pub_get(dir)
      write("after", path, final)
      pub_get(dir, "--enforce-lockfile")
      files = original.keys.to_h { |name| [name, File.read(File.join(@tmp, "after", name))] }
      solved = locked_packages(files.fetch(lock), dir)
      unless files.fetch(path) == final && hosted_version(solved, update.name) == update.target
        raise Error, "Unexpected solver output"
      end

      Result.new(files, original.keys.map { |name| diff(name) }.join)
    end

    private

    def read(path)
      @source.read(@base, path)
    end

    def write(tree, path, text)
      destination = File.join(@tmp, tree, path)
      FileUtils.mkdir_p(File.dirname(destination))
      File.write(destination, text)
    end

    def copy_manifests(root)
      pending = [root]
      seen = {}
      until pending.empty?
        path = pending.pop
        next if seen[path]

        seen[path] = true
        dir = File.dirname(path)
        overrides = path.sub(/pubspec\.yaml\z/, "pubspec_overrides.yaml")
        raise Error, "Unsupported overrides file" if @source.read(@base, overrides, optional: true)

        text = read(path)
        write("after", path, text)
        pending.concat(Manifest.new(text).local_manifests(dir))
      end
    end

    def locked_packages(text, dir)
      packages = Manifest.parse(text)["packages"]
      raise Error, "Invalid lockfile" unless packages.is_a?(Hash)

      packages.each_value do |entry|
        raise Error, "Invalid lock entry" unless entry.is_a?(Hash)

        source = entry["source"]
        description = entry["description"]
        next if source == "sdk"
        if source == "path" && description.is_a?(Hash) && description["relative"] == true
          Manifest.local_path(dir, description["path"])
          next
        end
        next if source == "hosted" && description.is_a?(Hash) && description["url"] == "https://pub.dev"

        raise Error, "Unsupported lockfile source"
      end
      packages
    end

    def hosted_version(packages, name)
      entry = packages[name]
      unless entry && entry["source"] == "hosted" && entry.dig("description", "name") == name &&
             /\A\d+\.\d+\.\d+(?:\+[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*)?\z/ === entry["version"]
        raise Error, "Expected a locked pub.dev version of #{name}"
      end
      entry["version"]
    end

    def pub_get(dir, *flags)
      flags << "--offline" if @offline
      env = { "PUB_HOSTED_URL" => nil, "DART_SUPPRESS_ANALYTICS" => "true" }
      _, _, status = Open3.capture3(env, "dart", "pub", "get", "--no-example", *flags,
                                    chdir: File.join(@tmp, "after", dir))
      raise Error, "dart pub get #{flags.join(' ')} failed" unless status.success?
    end

    def diff(path)
      out, _, status = Open3.capture3("diff", "-U", "6", "before/#{path}", "after/#{path}", chdir: @tmp)
      raise Error, "Cannot generate diff" unless [0, 1].include?(status.exitstatus)

      out
    end
  end
end
