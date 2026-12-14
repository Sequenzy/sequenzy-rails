# frozen_string_literal: true

require "base64"
require "cgi"
require "json"
require "net/http"
require "uri"

module Sequenzy
  module Rails
    class DeliveryError < StandardError
      attr_reader :status_code

      def initialize(message, status_code: nil)
        super(message)
        @status_code = status_code
      end
    end

    class DeliveryMethod
      DEFAULT_BASE_URL = "https://api.sequenzy.com"
      ENDPOINT_PATH = "/api/v1/transactional/send"
      STRUCTURAL_HEADERS = %w[
        from sender to cc bcc reply-to subject date message-id
        mime-version content-type content-transfer-encoding idempotency-key
      ].freeze

      attr_accessor :settings

      def initialize(settings = {})
        @settings = (settings || {}).transform_keys(&:to_sym)
      end

      def deliver!(mail)
        api_key = (@settings[:api_key] || ENV["SEQUENZY_API_KEY"]).to_s.strip
        raise DeliveryError, "Sequenzy api_key is required" if api_key.empty?

        base_url = (@settings[:base_url] || ENV["SEQUENZY_API_BASE_URL"] || DEFAULT_BASE_URL).to_s.sub(%r{/+\z}, "")
        uri = URI.parse("#{base_url}#{ENDPOINT_PATH}")
        payload = build_payload(mail)

        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = @settings.fetch(:open_timeout, 10)
        http.read_timeout = @settings.fetch(:read_timeout, 30)

        request = Net::HTTP::Post.new(uri.request_uri)
        request["Accept"] = "application/json"
        request["Content-Type"] = "application/json"
        request["Authorization"] = "Bearer #{api_key}"
        idempotency_key = extract_header(mail, "Idempotency-Key")
        request["Idempotency-Key"] = idempotency_key if idempotency_key && !idempotency_key.empty?
        request.body = JSON.generate(payload)

        response = http.request(request)
        status_code = response.code.to_i
        parsed = parse_json(response.body)

        if status_code >= 200 && status_code < 300 && parsed.is_a?(Hash) && parsed["success"] == true && parsed["emailSendId"].is_a?(String) && !parsed["emailSendId"].empty?
          mail.message_id = parsed["emailSendId"] if mail.respond_to?(:message_id=)
          return parsed
        end

        detail = if parsed.is_a?(Hash) && parsed["error"].is_a?(String)
                   redact_key(parsed["error"], api_key)
                 else
                   "unexpected response payload"
                 end
        raise DeliveryError.new("Sequenzy API error (HTTP #{status_code}): #{detail}", status_code: status_code)
      end

      private

      def build_payload(mail)
        to_list = format_addresses(mail[:to])
        raise DeliveryError, "Sequenzy delivery requires at least one recipient" if to_list.empty?

        payload = {
          "to" => to_list.length == 1 ? to_list.first : to_list,
          "subject" => mail.subject.to_s,
          "body" => resolve_html_body(mail)
        }

        from_list = format_addresses(mail[:from])
        payload["from"] = from_list.first unless from_list.empty?

        cc_list = format_addresses(mail[:cc])
        payload["cc"] = cc_list unless cc_list.empty?

        bcc_list = format_addresses(mail[:bcc])
        payload["bcc"] = bcc_list unless bcc_list.empty?

        reply_to_list = format_addresses(mail[:reply_to])
        payload["replyTo"] = reply_to_list.first unless reply_to_list.empty?

        attachments = build_attachments(mail)
        payload["attachments"] = attachments unless attachments.empty?

        custom_headers = build_custom_headers(mail)
        payload["headers"] = custom_headers unless custom_headers.empty?

        if @settings[:tracking_settings].is_a?(Hash)
          payload["trackingSettings"] = @settings[:tracking_settings]
        end

        payload
      end

      def resolve_html_body(mail)
        html = if mail.respond_to?(:html_part) && mail.html_part
                 mail.html_part.decoded
               elsif mail.respond_to?(:content_type) && mail.content_type.to_s.include?("text/html")
                 mail.decoded
               end
        return html.to_s if html && !html.to_s.empty?

        text = if mail.respond_to?(:text_part) && mail.text_part
                 mail.text_part.decoded
               else
                 mail.decoded
               end
        text_str = text.to_s
        return "" if text_str.empty?

        "<pre>#{CGI.escapeHTML(text_str)}</pre>"
      end

      def build_attachments(mail)
        return [] unless mail.respond_to?(:attachments) && mail.attachments

        mail.attachments.map do |att|
          item = {
            "filename" => att.filename.to_s,
            "content" => Base64.strict_encode64(att.decoded)
          }
          mime = att.respond_to?(:mime_type) ? att.mime_type : nil
          item["contentType"] = mime if mime && !mime.empty?
          if att.respond_to?(:inline?) && att.inline?
            cid = att.respond_to?(:cid) ? att.cid.to_s.delete("<>") : ""
            item["contentId"] = cid.empty? ? att.filename.to_s : cid
          end
          item
        end
      end

      def build_custom_headers(mail)
        return {} unless mail.respond_to?(:header_fields)

        headers = {}
        mail.header_fields.each do |field|
          name = field.name.to_s
          next if STRUCTURAL_HEADERS.include?(name.downcase)

          headers[name] = field.value.to_s
        end
        headers
      end

      def extract_header(mail, target_name)
        return nil unless mail.respond_to?(:header_fields)

        field = mail.header_fields.find { |f| f.name.to_s.casecmp?(target_name) }
        field&.value&.to_s
      end

      def format_addresses(field)
        return [] if field.nil?

        if field.respond_to?(:formatted)
          Array(field.formatted).map(&:to_s).reject(&:empty?)
        elsif field.respond_to?(:addrs)
          Array(field.addrs).map(&:format).reject(&:empty?)
        else
          Array(field).map(&:to_s).reject(&:empty?)
        end
      end

      def parse_json(raw)
        return nil if raw.nil? || raw.empty?

        JSON.parse(raw)
      rescue JSON::ParserError
        nil
      end

      def redact_key(message, key)
        return message if key.empty?

        message.gsub(key, "[REDACTED]")
      end
    end
  end
end
