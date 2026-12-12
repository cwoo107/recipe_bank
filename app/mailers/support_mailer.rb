# Support form messages (SupportRequestsController), to the support inbox.
# Reply-To is the sender, so answering is just hitting reply.
class SupportMailer < ApplicationMailer
  def new_request(support_request)
    @support_request = support_request
    @admin_url = admin_support_request_url(support_request)

    # The subject and address are the sender's own text: SupportRequest
    # strips line breaks from the subject and only accepts a plain address,
    # and squishing again here keeps anything else out of the headers.
    mail to: MarketingHelper::SUPPORT_EMAIL,
         reply_to: support_request.email,
         subject: support_request.mail_subject.squish
  end
end
