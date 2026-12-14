# sequenzy-rails

Official [Sequenzy](https://sequenzy.com) ActionMailer delivery method for Ruby on Rails.

Uses Ruby's built-in `Net::HTTP` with zero extra HTTP gem dependencies.

## Installation

Add to your `Gemfile`:

```ruby
gem "sequenzy-rails"
```

## Configuration

In `config/environments/production.rb`:

```ruby
config.action_mailer.delivery_method = :sequenzy
config.action_mailer.sequenzy_settings = {
  api_key: ENV.fetch("SEQUENZY_API_KEY")
  # Optional:
  # base_url: "https://api.sequenzy.com",
  # tracking_settings: { openTracking: false, clickTracking: false }
}
```

If `api_key` is omitted from `sequenzy_settings`, the delivery method automatically reads `ENV["SEQUENZY_API_KEY"]`.

## Features

- Auto-registers `:sequenzy` delivery method via `Rails::Railtie`
- HTML bodies with HTML-escaped `<pre>` plain-text fallback
- `from`, `to`, `cc`, `bcc`, `reply_to`, custom headers, and `Idempotency-Key`
- Regular and inline (`cid`) Base64 attachments
- Strict 2xx response validation and API key redaction in errors

## License

MIT
