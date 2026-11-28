require "digest"
require "erb"

module Maquina
  module Generators
    # Request error context (config/initializers/error_context.rb) and the
    # user/account filters on list_failures, shared by maquina:solid_errors (a
    # new app) and maquina:error_context (an app installed before they existed).
    #
    # An existing query or tool file is replaced only when it is byte for byte
    # what an earlier release wrote, so an app that edited one keeps its edits
    # and is told which file to update by hand.
    #
    # Every method is private: a public method on a generator is a Thor step.
    module ErrorContextFiles
      INITIALIZER = "config/initializers/error_context.rb"
      TEMPLATES = File.expand_path("templates", __dir__)

      # SHA256 of each file as maquina_generators 0.10.0 wrote it (both
      # --mcp-write variants of the tool file), before the filters.
      PREVIOUS_RENDERS = {
        "app/agents/errors_query.rb" => %w[61a14cfe852f2005a256bd667271308275cf6c509df06951c9ab5be16c475cca],
        "app/agents/failure_triage.rb" => %w[7bf90ca103c0e99a52c0aff64242f5c720dd875b5209ef8d6612ffa0301c6e95],
        "app/agents/list_failures_tool.rb" => %w[a2042eb14596743c5ef1e0d3907563cbeafef04a8e6a36f5e96505ebf495e738],
        "app/models/mcp/tools/solid_errors.rb" => %w[
          70bd6453f88d95af12c70431455bf8c26e48441832565b823d7447cbd0ad776c
          5afb3c1070d517cddeea318c75c822420d8a640ce7b587141e848c26e8b61640
        ]
      }.freeze

      private

      # Returns true when the initializer was written.
      def install_error_context_initializer
        return false if File.exist?(File.join(destination_root, INITIALIZER))

        create_file INITIALIZER, File.read(File.join(TEMPLATES, INITIALIZER))
        true
      end

      # Brings the query and tool files an earlier release wrote up to the
      # filters. Returns {upgraded: [paths], customized: [paths]}; a missing or
      # already current file is neither.
      def upgrade_error_context_files
        PREVIOUS_RENDERS.each_with_object({upgraded: [], customized: []}) do |(path, digests), result|
          full_path = File.join(destination_root, path)
          next unless File.exist?(full_path)

          current = File.read(full_path)
          latest = render_error_context_file(path, write: current.include?("def self.resolve_failure"))
          next if current == latest

          if digests.include?(Digest::SHA256.hexdigest(current))
            create_file path, latest, force: true
            result[:upgraded] << path
          else
            result[:customized] << path
          end
        end
      end

      def render_error_context_file(path, write:)
        source = File.join(TEMPLATES, path)
        return File.read(source) unless File.exist?("#{source}.tt")

        ERB.new(File.read("#{source}.tt"), trim_mode: "-").result_with_hash(write: write)
      end

      def say_error_context_installed(customized: [])
        say "Error context:", :green
        say "  #{INITIALIZER} tags every reported error with request_id, method, path,"
        say "  user_id and account_id (ids only), so list_failures can filter by user_id,"
        say "  account_id and since."
        customized.each do |path|
          say "  #{path} was edited, so it was kept as it is. Add the filters by hand:", :yellow
          say "    see #{File.join(TEMPLATES, path)}#{".tt" if File.exist?(File.join(TEMPLATES, "#{path}.tt"))}"
        end
        say ""
      end
    end
  end
end
