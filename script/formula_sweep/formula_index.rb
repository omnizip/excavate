# frozen_string_literal: true

require "yaml"

module FormulaSweep
  # Loads Fontist formula YAML files and yields only the archive-backed
  # resources. Google, Apple CDN, and Windows FOD resources are served
  # by other Fontist resource classes and never reach Excavate.
  class FormulaIndex
    ARCHIVE_SOURCES = [nil, "", "open"].freeze

    Resource = Struct.new(:formula, :formula_name, :name, :urls, :sha256,
                          :file_size, :expected_fonts, :expected_font_groups,
                          :sibling_count,
                          keyword_init: true) do
      def key
        "#{formula}##{name}"
      end

      # Published names of every style whose file is absent from +found+.
      # A style is satisfied by any of its accepted names: the published
      # font name or the installer's source_font (Office langpacks ship
      # ARBSQDTP.TTF_0002_1025 for ARBSQDTP.ttf).
      def missing_fonts(found)
        found_names = found.map(&:downcase)
        expected_font_groups.reject do |group|
          group.any? { |name| found_names.include?(name.downcase) }
        end.map(&:first)
      end
    end

    attr_reader :errors, :skipped_counts

    def initialize(formulas_dir)
      @formulas_dir = File.expand_path(formulas_dir)
      @errors = []
      @skipped_counts = Hash.new(0)
    end

    def resources
      @resources ||= Dir.glob(File.join(@formulas_dir, "**", "*.yml"))
        .flat_map { |path| formula_resources(path) }
    end

    private

    def formula_resources(path)
      data = load_formula(path)
      return [] unless data.is_a?(Hash) && data["resources"].is_a?(Hash)

      entries = archive_entries(data["resources"])
      entries.map do |name, body|
        build_resource(path, data, name, body, entries)
      end
    end

    def load_formula(path)
      YAML.safe_load_file(path, aliases: true)
    rescue Psych::Exception, Errno::ENOENT, ArgumentError => e
      @errors << { "formula" => relative(path),
                   "error" => "#{e.class}: #{e.message}" }
      nil
    end

    def archive_entries(resources)
      resources.each_with_object([]) do |(name, body), entries|
        next @skipped_counts["(invalid)"] += 1 unless body.is_a?(Hash)
        next entries << [name.to_s, body] if archive_source?(body["source"])

        @skipped_counts[body["source"].to_s] += 1
      end
    end

    def archive_source?(source)
      ARCHIVE_SOURCES.include?(source)
    end

    def build_resource(path, data, name, body, entries)
      Resource.new(**resource_attributes(path, data, name, body, entries))
    end

    def resource_attributes(path, data, name, body, entries)
      groups = font_groups(data)
      {
        formula: relative(path),
        formula_name: data["name"],
        name: name,
        urls: Array(body["urls"]).map(&:to_s),
        sha256: Array(body["sha256"]).map(&:to_s),
        file_size: body["file_size"].to_i,
        expected_fonts: groups.flatten.uniq, expected_font_groups: groups,
        sibling_count: entries.size
      }
    end

    # One group of accepted names per style or collection.
    def font_groups(data)
      style_groups(data) + collection_groups(data)
    end

    # Installers often store a font under an internal name that only the
    # formula's source_font maps to the published file (Office langpacks:
    # ARBSQDTP.TTF_0002_1025 -> ARBSQDTP.ttf), so either name satisfies
    # the style.
    def style_groups(data)
      Array(data["fonts"]).flat_map do |font|
        Array(font["styles"]).map do |style|
          accepted_names(style["font"], style["source_font"])
        end
      end
    end

    # Collections carry the same installer-name mapping through
    # source_filename (HGRGE.TTC_1041 -> HGRGE.ttc).
    def collection_groups(data)
      Array(data["font_collections"]).map do |item|
        accepted_names(item["filename"], item["source_filename"])
      end
    end

    def accepted_names(*names)
      names.compact.map { |name| File.basename(name.to_s) }
        .reject(&:empty?).uniq
    end

    def relative(path)
      path.delete_prefix("#{@formulas_dir}/")
    end
  end
end
