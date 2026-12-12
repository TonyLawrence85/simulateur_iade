# frozen_string_literal: true

require "test_helper"

module Iade
  module Ocr
    class AiFallbackExtractorTest < ActiveSupport::TestCase
      setup do
        @original_key = ENV.fetch("ANTHROPIC_API_KEY", nil)
      end

      teardown do
        ENV["ANTHROPIC_API_KEY"] = @original_key
      end

      test "returns nil without an API key configured (preserves existing behavior)" do
        ENV.delete("ANTHROPIC_API_KEY")

        assert_nil AiFallbackExtractor.call(file_path: fixture_file_path)
      end

      test "parses a successful Claude response into lines/header/totals" do
        ENV["ANTHROPIC_API_KEY"] = "test-key"

        body = {
          content: [{ text: {
            header: { profession: "iade", grade: "grade2", echelon: 4, quotite: 1.0,
                       statut: "titulaire", mois_paie: "2026-03" },
            lines: { "BT0" => "1234.56" },
            totals: { brut: "2500.00", net_paye: "2000.00" }
          }.to_json }]
        }.to_json

        fake_response = Net::HTTPOK.new("1.1", "200", "OK")
        fake_response.define_singleton_method(:body) { body }

        fake_http = Object.new
        fake_http.define_singleton_method(:use_ssl=) { |v| v }
        fake_http.define_singleton_method(:read_timeout=) { |v| v }
        fake_http.define_singleton_method(:request) { |_req| fake_response }

        # minitest 6 n'embarque plus minitest/mock (donc pas de `stub`) : on monkey-patche
        # Net::HTTP.new nous-mêmes, le temps du test, pour éviter tout appel réseau réel.
        original_new = Net::HTTP.method(:new)
        Net::HTTP.define_singleton_method(:new) { |*_args| fake_http }
        result = begin
          AiFallbackExtractor.call(file_path: fixture_file_path)
        ensure
          Net::HTTP.define_singleton_method(:new, original_new)
        end

        assert_equal "iade", result.header[:profession]
        assert_equal "1234.56", result.lines["BT0"]
        assert_equal "2500.00", result.totals[:brut]
      end

      private

      def fixture_file_path
        path = Rails.root.join("tmp", "ai_fallback_test_fixture.pdf")
        File.write(path, "%PDF-1.4 fake") unless File.exist?(path)
        path.to_s
      end
    end
  end
end
