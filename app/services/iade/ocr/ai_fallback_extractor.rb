# frozen_string_literal: true

require "net/http"
require "json"
require "base64"

module Iade
  module Ocr
    # Secours par IA (Claude/Anthropic) quand l'extraction par règles (Tesseract + regex) a une
    # confiance faible ou nulle (Lot 4). Appelé UNIQUEMENT depuis BulletinExtractor#call dans ce
    # cas précis — jamais à la place de l'extraction par règles quand elle fonctionne déjà, pour
    # limiter le coût et rester auditable. Sans clé ANTHROPIC_API_KEY, renvoie nil sans erreur :
    # le comportement existant (résultat Tesseract/règles tel quel) est alors inchangé.
    class AiFallbackExtractor
      Result = Struct.new(:lines, :header, :totals, keyword_init: true)

      MODEL = "claude-sonnet-5-5"
      ENDPOINT = URI("https://api.anthropic.com/v1/messages")

      def self.call(file_path:)
        new(file_path: file_path).call
      end

      def initialize(file_path:)
        @file_path = file_path.to_s
      end

      def call
        return nil if ENV["ANTHROPIC_API_KEY"].blank?

        response = request_extraction
        return nil unless response

        parse_response(response)
      rescue StandardError => e
        Rails.logger.warn("[Iade::Ocr::AiFallbackExtractor] #{e.class}: #{e.message}")
        nil
      end

      private

      def request_extraction
        http = Net::HTTP.new(ENDPOINT.host, ENDPOINT.port)
        http.use_ssl = true
        http.read_timeout = 60

        request = Net::HTTP::Post.new(ENDPOINT, {
                                        "content-type" => "application/json",
                                         "x-api-key" => ENV.fetch("ANTHROPIC_API_KEY"),
                                         "anthropic-version" => "2023-06-01"
                                      })
        request.body = JSON.generate(request_body)

        http_response = http.request(request)
        return nil unless http_response.is_a?(Net::HTTPSuccess)

        JSON.parse(http_response.body)
      end

      def request_body
        {
          model: MODEL,
          max_tokens: 1024,
          messages: [{
            role: "user",
            content: [
              { type: document_block_type, source: document_source },
              { type: "text", text: prompt }
            ]
          }]
        }
      end

      def document_block_type
        extension == ".pdf" ? "document" : "image"
      end

      def document_source
        {
          type: "base64",
          media_type: media_type,
          data: Base64.strict_encode64(File.binread(@file_path))
        }
      end

      def media_type
        case extension
        when ".jpg", ".jpeg" then "image/jpeg"
        when ".png" then "image/png"
        when ".heic" then "image/heic"
        else "application/pdf"
        end
      end

      def extension
        File.extname(@file_path).downcase
      end

      def prompt
        codes = Iade::Ocr::BulletinExtractor::KNOWN_CODES.keys.join(", ")
        <<~PROMPT
          Tu lis un bulletin de paie AP-HP (France). Réponds UNIQUEMENT avec un objet JSON strict,
          sans aucun texte autour, de la forme :
          {
            "header": { "mois_paie": "AAAA-MM", "statut": "titulaire|stagiaire|contractuel",
                        "echelon": <entier>, "quotite": <0.0-1.0>,
                        "profession": "iade|ide|as", "grade": "<code grade>" },
            "lines": { "<CODE>": "<montant en euros, point décimal>" },
            "totals": { "brut": "<montant>", "net_paye": "<montant>" }
          }
          N'utilise que des codes de lignes parmi cette liste connue : #{codes}.
          Si une information n'est pas visible sur le document, omets la clé plutôt que de
          deviner. Ne renvoie rien d'autre que ce JSON.
        PROMPT
      end

      def parse_response(response)
        text = response.dig("content", 0, "text")
        return nil if text.blank?

        match = text[/\{.*\}/m]
        return nil unless match

        json = JSON.parse(match)
        Result.new(
          lines: (json["lines"] || {}).transform_values(&:to_s),
          header: (json["header"] || {}).symbolize_keys,
          totals: (json["totals"] || {}).symbolize_keys
        )
      rescue JSON::ParserError
        nil
      end
    end
  end
end
