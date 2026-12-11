# frozen_string_literal: true

require "digest"
require "fileutils"
require "net/http"
require "tempfile"
require "uri"

module FormulaSweep
  class Fetcher
    # Errors are keyed by URL, or by :sha256 for invalid resource metadata.
    Result = Struct.new(:path, :errors, :skipped, keyword_init: true)
    REDIRECT_LIMIT = 5

    def initialize(cache_dir:)
      @cache_dir = File.expand_path(cache_dir)
    end

    def fetch(resource)
      if value(resource, :source) == "google"
        return Result.new(errors: {}, skipped: true)
      end

      checksums = checksums_for(resource)
      if checksums.empty?
        return Result.new(errors: {
                            sha256: "sha256 requires valid SHA256 checksums",
                          }, skipped: false)
      end

      fetch_archive(resource, checksums)
    end

    private

    def fetch_archive(resource, checksums)
      FileUtils.mkdir_p(@cache_dir)
      path = cache_path(resource, checksums)
      if File.file?(path) && checksums.include?(Digest::SHA256.file(path).hexdigest)
        return Result.new(path: path, errors: {}, skipped: false)
      end

      FileUtils.rm_f(path)
      fetch_urls(Array(value(resource, :urls)), path, checksums)
    end

    # Cache under "<sha>/<served name>": Fontist names a download after
    # the response, and Excavate passes a non-archive file through under
    # its own basename, so the served name has to survive the cache for
    # the sweep to see exactly what Fontist sees. Naming by the
    # formula's resource key instead produced false misses whenever the
    # key and the served filename differed (Fixedsys Excelsior: key
    # Fixedsys_Excelsior.ttf, served FSEX302.ttf). A flat "<sha>" file
    # from the earlier layout is migrated into the named layout rather
    # than reused directly: it carries no extension, so a bare font
    # resource would reach Excavate nameless and the font scan would
    # miss it.
    def cache_path(resource, checksums)
      flat = File.join(@cache_dir, checksums.first)
      name = served_filename(resource)
      return flat if name.empty? || name == "." || name.start_with?(".")

      named = File.join(flat, name)
      migrate_flat_entry(flat, named) if File.file?(flat)
      named
    end

    def served_filename(resource)
      name = served_url_filename(resource)
      return name unless name.empty? || name == "/"

      File.basename(value(resource, :name).to_s)
    end

    def served_url_filename(resource)
      url = Array(value(resource, :urls)).first.to_s
      File.basename(URI.parse(url).path.to_s)
    rescue URI::InvalidURIError
      ""
    end

    def migrate_flat_entry(flat, named)
      staged = "#{flat}.migrating"
      File.rename(flat, staged)
      FileUtils.mkdir_p(flat)
      File.rename(staged, named)
    rescue StandardError
      File.rename(staged, flat) if File.file?(staged) && !File.exist?(flat)
      raise
    end

    def checksums_for(resource)
      checksums = Array(value(resource, :sha256)).map do |checksum|
        checksum.to_s.downcase
      end
      return [] unless checksums.all? do |checksum|
        checksum.match?(/\A[0-9a-f]{64}\z/)
      end

      checksums
    end

    def fetch_urls(urls, path, checksums)
      errors = {}
      urls.each do |url|
        download(url, path, checksums)
        return Result.new(path: path, errors: errors, skipped: false)
      rescue StandardError => e
        errors[url] = "#{e.class}: #{e.message}"
      end
      Result.new(errors: errors, skipped: false)
    end

    def value(resource, key)
      resource[key.to_s] || resource[key]
    end

    def download(url, path, checksums)
      Tempfile.create(["archive-", ".part"], @cache_dir) do |file|
        file.binmode
        transfer(URI.parse(url), file, REDIRECT_LIMIT)
        file.close
        actual = Digest::SHA256.file(file.path).hexdigest
        unless checksums.include?(actual)
          raise IOError, "SHA256 mismatch: got #{actual}"
        end

        FileUtils.mkdir_p(File.dirname(path))
        File.rename(file.path, path)
      end
    end

    def transfer(uri, file, redirects)
      case uri.scheme
      when "file"
        transfer_file(uri, file)
      when "http", "https"
        transfer_http(uri, file, redirects)
      else
        raise ArgumentError, "unsupported URL scheme: #{uri.scheme}"
      end
    end

    def transfer_file(uri, file)
      unless uri.host.nil? || ["", "localhost"].include?(uri.host)
        raise ArgumentError, "file URL must refer to the local host"
      end

      path = URI::DEFAULT_PARSER.unescape(uri.path)
      path = path.delete_prefix("/") if path.match?(%r{\A/[A-Za-z]:/})
      File.open(path, "rb") do |source|
        IO.copy_stream(source, file)
      end
    end

    def transfer_http(uri, file, redirects)
      options = { use_ssl: uri.scheme == "https",
                  open_timeout: 30, read_timeout: 60 }
      Net::HTTP.start(uri.host, uri.port, **options) do |http|
        http.request(Net::HTTP::Get.new(uri)) do |response|
          handle_response(response, uri, file, redirects)
        end
      end
    end

    def handle_response(response, uri, file, redirects)
      case response
      when Net::HTTPSuccess
        response.read_body { |chunk| file.write(chunk) }
      when Net::HTTPRedirection
        follow_redirect(response, uri, file, redirects)
      else
        raise IOError, "HTTP #{response.code} #{response.message}"
      end
    end

    def follow_redirect(response, uri, file, redirects)
      raise IOError, "too many redirects" if redirects.zero?
      raise IOError, "redirect without Location" unless response["location"]

      target = URI.join(uri.to_s, response["location"])
      unless %w[http https].include?(target.scheme)
        raise IOError, "unsupported redirect scheme: #{target.scheme}"
      end

      transfer_http(target, file, redirects - 1)
    end
  end
end
