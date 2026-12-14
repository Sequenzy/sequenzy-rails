# frozen_string_literal: true

require "minitest/autorun"
require "socket"
require "webrick"
require_relative "../lib/sequenzy-rails"

class DeliveryMethodTest < Minitest::Test
  FakeField = Struct.new(:name, :value)
  FakeAddressField = Struct.new(:formatted)
  FakePart = Struct.new(:decoded)
  FakeAttachment = Struct.new(:filename, :decoded, :mime_type, :inline_flag, :cid) do
    def inline?
      !!inline_flag
    end
  end

  class FakeMail
    attr_accessor :subject, :html_part, :text_part, :decoded, :content_type, :attachments, :header_fields, :message_id

    def initialize(fields = {})
      @fields = fields
      @attachments = []
      @header_fields = []
    end

    def [](key)
      @fields[key]
    end
  end

  def test_sends_html_email_with_headers_and_attachments
    captured = {}

    with_mock_server do |base_url|
      method = Sequenzy::Rails::DeliveryMethod.new(
        api_key: "seq_live_ruby_test",
        base_url: base_url,
        tracking_settings: { openTracking: false, clickTracking: false }
      )

      mail = FakeMail.new(
        from: FakeAddressField.new(["Support <sender@example.com>"]),
        to: FakeAddressField.new(["Ada <ada@example.com>"]),
        cc: FakeAddressField.new(["team@example.com"]),
        bcc: FakeAddressField.new(["archive@example.com"]),
        reply_to: FakeAddressField.new(["replies@example.com"])
      )
      mail.subject = "Welcome"
      mail.html_part = FakePart.new("<h1>Hello</h1>")
      mail.attachments = [
        FakeAttachment.new("hello.txt", "hello", "text/plain", false, nil),
        FakeAttachment.new("logo.png", "\x00\xFF".b, "image/png", true, "<logo>")
      ]
      mail.header_fields = [
        FakeField.new("X-Ticket", "99"),
        FakeField.new("Idempotency-Key", "idem_99"),
        FakeField.new("Subject", "Welcome")
      ]

      result = method.deliver!(mail)
      assert_equal "send_rb_1", result["emailSendId"]
      assert_equal "send_rb_1", mail.message_id
    end
  end

  def test_escapes_plain_text_fallback
    captured_body = nil

    server = WEBrick::HTTPServer.new(
      Port: 0,
      BindAddress: "127.0.0.1",
      Logger: WEBrick::Log.new(File::NULL),
      AccessLog: []
    )
    server.mount_proc("/api/v1/transactional/send") do |req, res|
      captured_body = JSON.parse(req.body)
      res.status = 200
      res["Content-Type"] = "application/json"
      res.body = JSON.generate({ success: true, emailSendId: "send_rb_text" })
    end
    thread = Thread.new { server.start }

    begin
      method = Sequenzy::Rails::DeliveryMethod.new(
        api_key: "seq_live_ruby_test",
        base_url: "http://127.0.0.1:#{server.config[:Port]}"
      )
      mail = FakeMail.new(
        from: FakeAddressField.new(["sender@example.com"]),
        to: FakeAddressField.new(["user@example.com"])
      )
      mail.subject = "OTP"
      mail.decoded = 'Code <1234> & "ok"'

      method.deliver!(mail)
      assert_equal "<pre>Code &lt;1234&gt; &amp; &quot;ok&quot;</pre>", captured_body["body"]
    ensure
      server.shutdown
      thread.join(2)
    end
  end

  def test_rejects_unconfirmed_200_and_redacts_api_key
    calls = 0
    server = WEBrick::HTTPServer.new(
      Port: 0,
      BindAddress: "127.0.0.1",
      Logger: WEBrick::Log.new(File::NULL),
      AccessLog: []
    )
    server.mount_proc("/api/v1/transactional/send") do |_req, res|
      calls += 1
      res["Content-Type"] = "application/json"
      if calls == 1
        res.status = 200
        res.body = JSON.generate({ ok: true })
      else
        res.status = 401
        res.body = JSON.generate({ error: "Invalid key seq_secret_ruby" })
      end
    end
    thread = Thread.new { server.start }

    begin
      method = Sequenzy::Rails::DeliveryMethod.new(
        api_key: "seq_secret_ruby",
        base_url: "http://127.0.0.1:#{server.config[:Port]}"
      )
      mail = FakeMail.new(
        from: FakeAddressField.new(["sender@example.com"]),
        to: FakeAddressField.new(["user@example.com"])
      )
      mail.subject = "Fail"
      mail.html_part = FakePart.new("<p>Fail</p>")

      err1 = assert_raises(Sequenzy::Rails::DeliveryError) { method.deliver!(mail) }
      assert_equal 200, err1.status_code

      err2 = assert_raises(Sequenzy::Rails::DeliveryError) { method.deliver!(mail) }
      assert_equal 401, err2.status_code
      refute_includes err2.message, "seq_secret_ruby"
      assert_includes err2.message, "[REDACTED]"
    ensure
      server.shutdown
      thread.join(2)
    end
  end

  private

  def with_mock_server
    server = WEBrick::HTTPServer.new(
      Port: 0,
      BindAddress: "127.0.0.1",
      Logger: WEBrick::Log.new(File::NULL),
      AccessLog: []
    )
    server.mount_proc("/api/v1/transactional/send") do |req, res|
      assert_equal "Bearer seq_live_ruby_test", req["Authorization"]
      assert_equal "idem_99", req["Idempotency-Key"]
      body = JSON.parse(req.body)
      assert_equal "Support <sender@example.com>", body["from"]
      assert_equal "Ada <ada@example.com>", body["to"]
      assert_equal ["team@example.com"], body["cc"]
      assert_equal ["archive@example.com"], body["bcc"]
      assert_equal "replies@example.com", body["replyTo"]
      assert_equal "Welcome", body["subject"]
      assert_equal "<h1>Hello</h1>", body["body"]
      assert_equal({ "X-Ticket" => "99" }, body["headers"])
      assert_equal({ "openTracking" => false, "clickTracking" => false }, body["trackingSettings"])
      assert_equal "aGVsbG8=", body["attachments"][0]["content"]
      assert_equal "logo", body["attachments"][1]["contentId"]

      res.status = 200
      res["Content-Type"] = "application/json"
      res.body = JSON.generate({ success: true, emailSendId: "send_rb_1" })
    end
    thread = Thread.new { server.start }
    yield "http://127.0.0.1:#{server.config[:Port]}"
  ensure
    server&.shutdown
    thread&.join(2)
  end
end
