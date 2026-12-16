require "test_helper"
require "minitest/mock"

class CloudflareDeliveryTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:response, :sent) do
    def request(req)
      self.sent = req
      response
    end
  end

  test "posts the whole message and its envelope to the account's endpoint" do
    http = deliver(email(bcc: "hidden@example.com"), 200, success)
    body = JSON.parse(http.sent.body)

    assert_equal "/client/v4/accounts/acct123/email/sending/send_raw", http.sent.path
    assert_equal "Bearer token456", http.sent["Authorization"]
    assert_equal "no-reply@thehomemakershaven.com", body["from"]
    assert_equal [ "alice@example.com", "hidden@example.com" ], body["recipients"]

    sent = Mail.new(body["mime_message"])
    assert_equal "Café dinner 🍞", sent.subject
    assert_equal "HomemakersHaven <no-reply@thehomemakershaven.com>", sent[:from].to_s
    assert_equal "Crème brûlée", sent.body.decoded.force_encoding("UTF-8").strip
    assert_no_match "hidden@example.com", body["mime_message"]
  end

  test "raises with Cloudflare's reason when the message is refused" do
    error = assert_raises(CloudflareDelivery::Error) do
      deliver(email, 403, failure(10204, "email.sending.error.email.sender_not_configured"))
    end
    assert_match "HTTP 403", error.message
    assert_match "sender_not_configured (10204)", error.message
    assert_no_match "token456", error.message
  end

  test "raises when the answer isn't JSON" do
    error = assert_raises(CloudflareDelivery::Error) { deliver(email, 502, "<html>Bad gateway</html>") }
    assert_match "HTTP 502", error.message
  end

  test "a suppressed recipient doesn't raise" do
    assert_nothing_raised { deliver(email, 400, failure(10205, "email.sending.error.email.recipient_suppressed")) }
  end

  test "a bounce is logged without the address" do
    log = StringIO.new
    Rails.stub(:logger, ActiveSupport::Logger.new(log)) do
      deliver(email, 200, success(permanent_bounces: [ "alice@example.com" ]))
    end
    assert_match "1 permanent bounces", log.string
    assert_no_match "alice@example.com", log.string
  end

  test "Action Mailer knows it as :cloudflare" do
    assert_equal CloudflareDelivery, ActionMailer::Base.delivery_methods[:cloudflare]
  end

  private

  def email(**headers)
    Mail.new({ from: "HomemakersHaven <no-reply@thehomemakershaven.com>", to: "alice@example.com",
               subject: "Café dinner 🍞", body: "Crème brûlée", charset: "UTF-8" }.merge(headers))
  end

  def deliver(mail, status, body)
    response = Net::HTTPResponse::CODE_TO_OBJ.fetch(status.to_s).new("1.1", status.to_s, "")
    response.define_singleton_method(:body) { body }
    http = FakeHttp.new(response)

    Net::HTTP.stub(:start, ->(*, **, &block) { block.call(http) }) do
      CloudflareDelivery.new(account_id: "acct123", api_token: "token456").deliver!(mail)
    end
    http
  end

  def success(**result)
    { success: true, errors: [], result: { message_id: "<abc@thehomemakershaven.com>", delivered: [], permanent_bounces: [],
                                           queued: [], suppressed_recipients: [] }.merge(result) }.to_json
  end

  def failure(code, message)
    { success: false, errors: [ { code:, message: } ], result: nil }.to_json
  end
end
