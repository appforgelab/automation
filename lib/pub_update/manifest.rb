# frozen_string_literal: true

require "yaml"
require "pathname"

module PubUpdate
  class Manifest
    SECTIONS = %w[dependencies dev_dependencies].freeze
    VERSION = /\A\^?(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\z/
    Intent = Data.define(:section, :name, :before, :after) do
      def target
        after.delete_prefix("^")
      end
    end

    def self.parse(text)
      tree = YAML.parse_stream(text)
      raise Error, "Expected one YAML document" unless tree.children.one?

      # safe_load alone silently keeps the last occurrence of duplicate keys.
      tree.each do |node|
        next unless node.mapping?

        keys = node.children.each_slice(2).map do |key, _|
          raise Error, "Expected simple YAML keys" unless key.scalar?

          key.value
        end
        raise Error, "Duplicate YAML key" unless keys.uniq == keys
      end
      data = YAML.safe_load(text)
      raise Error, "Expected a YAML mapping" unless data.is_a?(Hash)

      data
    rescue Psych::Exception
      raise Error, "Invalid or unsupported YAML"
    end

    def self.intent(original, proposed)
      old = new(original)
      current = new(proposed)
      changes = SECTIONS.flat_map do |section|
        old.dependencies(section).filter_map do |name, before|
          after = current.dependencies(section)[name]
          Intent.new(section, name, before, after) unless before == after
        end
      end
      update = changes.first
      unless changes.one? && /\A[a-zA-Z_]\w*\z/ === update.name &&
             VERSION === update.before && VERSION === update.after &&
             (parts(update.target) <=> parts(update.before.delete_prefix("^"))).positive? &&
             old.replace(update, update.after) == proposed
        raise Error, "Expected a single direct stable version bump"
      end

      update
    end

    def self.parts(version)
      version.split(".").map(&:to_i)
    end

    def initialize(text)
      @text = text
      @data = Manifest.parse(text)
      if @data.keys.intersect?(%w[dependency_overrides workspace resolution])
        raise Error, "Overrides and workspaces are not supported"
      end
    end

    def dependencies(section)
      entries = @data[section]
      return {} if entries.nil?
      raise Error, "Invalid dependency section" unless entries.is_a?(Hash)

      entries
    end

    def replace(update, constraint)
      value = dependencies(update.section)[update.name]
      raise Error, "Base constraint changed" unless [update.before, update.after].include?(value)

      # Preserve comments, quoting, ordering and formatting. Only accept an
      # unambiguous single-line scalar and check the result structurally.
      pattern = /^( +#{Regexp.escape(update.name)}: +["']?)#{Regexp.escape(value)}(?=["']? *(?:#|\r?$))/
      edited = @text.sub(pattern) { Regexp.last_match(1) + constraint }
      expected = @data.merge(update.section => dependencies(update.section).merge(update.name => constraint))
      raise Error, "Unsupported constraint layout" unless Manifest.parse(edited) == expected

      edited
    end

    def self.local_path(dir, path)
      unless path.is_a?(String) && path.match?(%r{\A[\w./-]+\z}) && !path.start_with?("/")
        raise Error, "Expected a relative dependency path"
      end

      local = Pathname(dir).join(path, "pubspec.yaml").cleanpath.to_s
      raise Error, "Dependency outside repository" if local.start_with?("../")

      local
    end

    def local_manifests(dir)
      SECTIONS.flat_map do |section|
        dependencies(section).values.filter_map do |spec|
          next if spec.is_a?(String) || spec.nil?
          next if spec.is_a?(Hash) && %w[flutter dart].include?(spec["sdk"]) && (spec.keys - %w[sdk version]).empty?

          path = spec["path"] if spec.is_a?(Hash)
          unless path.is_a?(String) && (spec.keys - %w[path version]).empty?
            raise Error, "Unsupported dependency source"
          end
          Manifest.local_path(dir, path)
        end
      end
    end
  end
end
