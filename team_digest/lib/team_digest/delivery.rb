# frozen_string_literal: true

module TeamDigest
  # Sends the mails of one run, one recipient at a time, so that one failure does not stop the others.
  class Delivery
    attr_reader :sent, :failed

    # With +dry_run+ each mail is written to +out+ instead of sent.
    def initialize(dry_run:, out:)
      @dry_run = dry_run
      @out = out
      @sent = []
      @failed = []
    end

    # The block builds the user's mail, or returns nil when there is nothing to send them. +done+ is called when
    # the run succeeded for this user: their mail went out, or there was none to send. An error in either is that
    # user's failure, and so is a mail that cannot go out (a dry run only says so).
    def deliver(user, done: nil)
      raising_delivery_errors do
        mail = yield
        if mail
          # Redmine drops such a mail without raising anything.
          problem = undeliverable(user)
          next refuse(user, mail, problem) if problem

          @dry_run ? preview("would send to #{user.mail}", mail) : send_quietly(mail)
          @sent << user.id
        end
        done&.call
      end
    rescue StandardError => e
      # Error messages can hold addresses or ticket text, so only class names are logged.
      cause = " (cause: #{e.cause.class})" if e.cause
      Rails.logger.error("team_digest: mail to user #{user.id} failed: #{e.class}#{cause}")
      @failed << user.id
    end

    private

    # Redmine only logs a delivery error, with its message, unless this is set. Production does not set it.
    def raising_delivery_errors
      was = ActionMailer::Base.raise_delivery_errors
      ActionMailer::Base.raise_delivery_errors = true
      yield
    ensure
      ActionMailer::Base.raise_delivery_errors = was
    end

    # At debug level Rails writes the whole mail to the log.
    def send_quietly(mail)
      logger = ActionMailer::Base.logger
      return mail.deliver_now unless logger.respond_to?(:silence)

      logger.silence(::Logger::INFO) { mail.deliver_now }
    end

    def undeliverable(user)
      if user.mail.blank?
        'no email address'
      elsif !ActionMailer::Base.perform_deliveries
        'email delivery is not configured'
      end
    end

    def refuse(user, mail, problem)
      if @dry_run
        preview("would NOT send to user #{user.id} (#{problem})", mail)
      else
        Rails.logger.error("team_digest: mail to user #{user.id} failed: #{problem}")
        @failed << user.id
      end
    end

    def preview(heading, mail)
      @out.write("#{heading}: #{mail.subject}\n\n#{(mail.text_part || mail).decoded}\n\n")
    end
  end
end
