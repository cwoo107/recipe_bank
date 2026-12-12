require "test_helper"

class SupportMailerTest < ActionMailer::TestCase
  def support_request(**attributes)
    SupportRequest.create!({ user: users(:one), household: households(:one), email: "alice@example.com",
                             topic: "bug", subject: "The list won't save",
                             message: "I pressed save & nothing happened.\n\nSecond paragraph.",
                             what_they_were_doing: "Adding <b>milk</b>", what_they_expected: "To see it saved",
                             page_path: "/grocery_list", user_agent: "Mozilla/5.0 Test", source: "web" }.merge(attributes))
  end

  test "goes to the support inbox, with Reply-To the sender and the topic in the subject" do
    email = SupportMailer.new_request(support_request)

    assert_equal [ MarketingHelper::SUPPORT_EMAIL ], email.to
    assert_equal [ "alice@example.com" ], email.reply_to
    assert_equal "[Bug] The list won't save", email.subject
    assert_match "no-reply@thehomemakershaven.com", email[:from].to_s

    [ email.html_part.body.to_s, email.text_part.body.to_s ].each do |body|
      assert_match "Report a bug", body
      assert_match "alice@example.com", body
      assert_match "/grocery_list", body
      assert_match "Mozilla/5.0 Test", body
      assert_match "To see it saved", body
      assert_match %r{/admin/support_requests/\d+}, body
    end
    assert_match "Doe Household", email.text_part.body.to_s
  end

  test "line breaks in the subject never reach the headers" do
    request = support_request(subject: "Hi\r\nBcc: evil@example.com\r\nX-Injected: yes")
    email = SupportMailer.new_request(request)

    assert_equal "[Bug] Hi Bcc: evil@example.com X-Injected: yes", email.subject
    assert_nil email.bcc
    assert_nil email["X-Injected"]
    assert_no_match(/\r|\n/, email.subject)
  end

  test "what they typed is escaped in the HTML part and plain in the text part" do
    email = SupportMailer.new_request(support_request(message: "<script>alert('x')</script> & more text"))

    html = email.html_part.body.to_s
    assert_no_match "<script>", html
    assert_match "&lt;script&gt;", html
    assert_no_match "<b>milk</b>", html
    assert_match "&lt;b&gt;milk&lt;/b&gt;", html

    text = email.text_part.body.to_s
    assert_match "<script>alert('x')</script> & more text", text
    assert_match "Adding <b>milk</b>", text
  end

  test "keeps their paragraphs in the HTML part" do
    html = SupportMailer.new_request(support_request).html_part.body.to_s
    assert_match "save &amp; nothing happened.</p>", html
    assert_match ">Second paragraph.</p>", html
  end

  test "a visitor's request says they weren't signed in" do
    email = SupportMailer.new_request(support_request(user: nil, household: nil, email: "visitor@example.com", topic: "feature",
                                                      subject: "Dark mode", what_they_were_doing: nil, what_they_expected: nil))
    assert_equal "[Feature request] Dark mode", email.subject
    assert_equal [ "visitor@example.com" ], email.reply_to
    assert_match "not signed in", email.text_part.body.to_s
    assert_no_match "What they were doing", email.text_part.body.to_s
  end
end
