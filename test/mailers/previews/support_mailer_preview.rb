# Preview at http://localhost:3000/rails/mailers/support_mailer — shows the
# newest support request, so send one from /support first.
class SupportMailerPreview < ActionMailer::Preview
  def new_request
    SupportMailer.new_request(SupportRequest.newest_first.first!)
  end
end
