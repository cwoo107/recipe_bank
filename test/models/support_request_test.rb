require "test_helper"

class SupportRequestTest < ActiveSupport::TestCase
  def build(**attributes)
    SupportRequest.new({ email: "visitor@example.com", topic: "help", subject: "A question",
                         message: "How do I add someone to my household?" }.merge(attributes))
  end

  test "a complete request is valid" do
    assert build.valid?
  end

  test "topic must be one of the form's choices" do
    SupportRequest::TOPICS.each_key { |topic| assert build(topic:).valid?, topic }

    assert_not build(topic: "sales").valid?
    assert_not build(topic: nil).valid?
  end

  test "email, subject and message are required, with length limits" do
    assert_not build(email: "").valid?
    assert_not build(email: "not an email").valid?
    assert_not build(email: "a@example.com\nBcc: b@example.com").valid?
    assert_not build(subject: " ").valid?
    assert_not build(subject: "x" * (SupportRequest::SUBJECT_MAX_LENGTH + 1)).valid?
    assert_not build(message: "").valid?
    assert_not build(message: "Too short").valid?
    assert_not build(message: "x" * (SupportRequest::MESSAGE_MAX_LENGTH + 1)).valid?
    assert_not build(topic: "bug", what_they_expected: "x" * (SupportRequest::BUG_DETAIL_MAX_LENGTH + 1)).valid?
  end

  test "the subject loses line breaks and other control characters" do
    request = build(subject: "Help\r\nBcc: evil@example.com\tplease")
    assert_equal "Help Bcc: evil@example.com please", request.subject
    assert_equal "[Help] Help Bcc: evil@example.com please", request.mail_subject
  end

  test "the email is tidied" do
    assert_equal "visitor@example.com", build(email: "  Visitor@Example.com ").email
  end

  test "the bug prompts are kept only for bugs" do
    bug = build(topic: "bug", what_they_were_doing: "Saving a recipe", what_they_expected: "It to save")
    bug.validate
    assert_equal [ "Saving a recipe", "It to save" ], [ bug.what_they_were_doing, bug.what_they_expected ]

    other = build(topic: "feature", what_they_were_doing: "Saving a recipe", what_they_expected: "It to save")
    other.validate
    assert_nil other.what_they_were_doing
    assert_nil other.what_they_expected
  end

  test "mail subjects start with the topic" do
    assert_equal "[Bug] It broke", build(topic: "bug", subject: "It broke").mail_subject
    assert_equal "[Feature request] Dark mode", build(topic: "feature", subject: "Dark mode").mail_subject
    assert_equal "[Billing] Refund", build(topic: "billing", subject: "Refund").mail_subject
  end

  test "page paths are same-site paths only" do
    assert_equal "/meals", SupportRequest.path_from_referer("https://example.com/meals?week=2", host: "example.com")
    assert_nil SupportRequest.path_from_referer("https://evil.example/meals", host: "example.com")
    assert_nil SupportRequest.path_from_referer("https://example.com/support", host: "example.com")
    assert_nil SupportRequest.path_from_referer("not a url at all ::", host: "example.com")
    assert_nil SupportRequest.path_from_referer(nil, host: "example.com")

    assert_equal "/recipes", build(page_path: "/recipes").page_path
    assert_nil build(page_path: "//evil.example/x").page_path
    assert_nil build(page_path: "https://evil.example/x").page_path
  end

  test "resolving records who and when; reopening clears it" do
    admin = users(:three)
    request = build
    request.save!

    request.resolve!(by: admin)
    assert request.resolved?
    assert_equal admin, request.resolved_by
    assert_includes SupportRequest.resolved, request

    request.reopen!
    assert_not request.resolved?
    assert_nil request.resolved_by
    assert_includes SupportRequest.unresolved, request
  end
end
