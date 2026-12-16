# frozen_string_literal: true

require "open3"

module PubUpdate
  # Read individual blobs without checking out either revision or applying
  # repository-defined filters. Never materialize the proposed tree.
  class Repository
    def initialize(path)
      @path = path
    end

    def revision(ref)
      git("rev-parse", "--verify", "--end-of-options", "#{ref}^{commit}").strip
    end

    def proposal(base, head)
      ancestors = git("merge-base", "--all", base, head).lines.map(&:strip)
      raise Error, "Expected one merge base" unless ancestors.one?

      ancestor = ancestors.first
      paths = git("diff-tree", "-r", "--no-renames", "--name-only", "-z", ancestor, head).split("\0")
      path = paths.find { |p| File.basename(p) == "pubspec.yaml" }
      unless path && path.match?(%r{\A(?:[\w-][\w.-]*/)*pubspec\.yaml\z}) &&
             (paths - [path, path.sub(/yaml\z/, "lock")]).empty?
        raise Error, "Expected one pubspec.yaml and optionally its lockfile"
      end

      # Check the proposed lockfile's mode, never its contents.
      blob_id(head, path.sub(/yaml\z/, "lock"))
      [path, Manifest.intent(read(ancestor, path), read(head, path))]
    end

    def read(sha, path, optional: false)
      oid = blob_id(sha, path, optional: optional)
      git("cat-file", "blob", oid) if oid
    end

    private

    def blob_id(sha, path, optional: false)
      entry = git("ls-tree", "--full-tree", "-z", sha, "--", path)
      return nil if entry.empty? && optional

      mode, type, oid = entry.split("\t", 2).first.to_s.split
      raise Error, "Expected a regular file: #{path}" unless mode == "100644" && type == "blob"

      oid
    end

    def git(*args)
      out, _, status = Open3.capture3("git", "--literal-pathspecs", *args, chdir: @path)
      raise Error, "Git #{args.first} failed; check repository history and revisions" unless status.success?

      out
    end
  end
end
