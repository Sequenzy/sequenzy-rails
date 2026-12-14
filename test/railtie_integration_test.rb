# frozen_string_literal: true

require "json"
require "logger"
require "minitest/autorun"
require "webrick"
require "rails"
require "action_mailer/railtie"
require_relative "../lib/sequenzy-rails"

class SequenzyTestApp < Rails::Application; end

class RailtieIntegrationTest < Minitest::Test
  def test_railtie_registers_sequenzy_before_action_mailer_set_configs
    captured = []
    server = WEBrick::HTTPServer.new(
      Port: 0,
      BindAddress: "127.0.0.1",
      Logger: WEBrick::Log.new(File::NULL),
      AccessLog: []
    )
    server.mount_proc("/api/v1/transactional/send") do |req, res|
      captured << { auth: req["Authorization"], body: JSON.parse(req.body) }
      res.status = 200
      res["Content-Type"] = "application/json"
      res.body = JSON.generate({ success: true, emailSendId: "send_railtie_1" })
    end
    thread = Thread.new { server.start }
    port = server.config[:Port]

    SequenzyTestApp.config.eager_load = false
    SequenzyTestApp.config.secret_key_base = "railtie-test-secret"
    SequenzyTestApp.config.logger = Logger.new(File::NULL)
    SequenzyTestApp.config.action_mailer.delivery_method = :sequenzy
    SequenzyTestApp.config.action_mailer.sequenzy_settings = {
      api_key: "seq_live_railtie_test",
      base_url: "http://127.0.0.1:#{port}"
    }
    SequenzyTestApp.initialize!

    mailer_class = Class.new(ActionMailer::Base) do
      default from: "Acme <hello@acme.dev>"

      def welcome
        mail(to: "ada@acme.dev", subject: "Railtie Test") do |format|
          format.html { render html: "<p>Hello Railtie</p>".html_safe }
        end
      end
    end

    message = mailer_class.welcome.deliver_now

    assert_equal "send_railtie_1", message.message_id
    assert_equal 1, captured.length
    assert_equal "Bearer seq_live_railtie_test", captured[0][:auth]
    assert_equal "<p>Hello Railtie</p>", captured[0][:body]["body"]
  ensure
    server&.shutdown
    thread&.join(2)
  end
end
