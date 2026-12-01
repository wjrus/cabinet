class GoogleSignIn
  def self.configured?
    ENV["GOOGLE_CLIENT_ID"].present? && ENV["GOOGLE_CLIENT_SECRET"].present?
  end

  def self.password_enabled?
    ENV["GOOGLE_CLIENT_ID"].blank? && ENV["GOOGLE_CLIENT_SECRET"].blank?
  end

  def self.allowed_email?(email)
    ENV.fetch("CABINET_ADMIN_EMAILS", "").split(",").any? { |entry| entry.strip.casecmp?(email) }
  end

  def self.authenticate(auth)
    return unless configured? && auth&.provider == "google_oauth2"

    claims = auth.dig("extra", "raw_info")
    email = claims&.fetch("email", nil).to_s.strip.downcase
    subject = auth.uid
    return unless claims&.fetch("email_verified", nil) == true && claims["sub"] == subject
    return unless subject.is_a?(String) && subject.bytesize.between?(1, 255) && subject.present?
    return unless email.match?(URI::MailTo::EMAIL_REGEXP) && allowed_email?(email)

    # Workspace and Gmail addresses are managed by Google. A verified external
    # address does not establish that the Google account still owns that mailbox.
    return unless email.end_with?("@gmail.com") || (claims["hd"].is_a?(String) && claims["hd"].present?)

    CatalogAccount.transaction do
      account = CatalogAccount.lock.find_by(google_subject: subject) || CatalogAccount.lock.find_by(email: email)
      if account
        next if account.google_subject && account.google_subject != subject

        account.assign_attributes(email: email, google_subject: subject)
        account.save! if account.changed?
        account
      else
        CatalogAccount.create!(email: email, google_subject: subject, password: SecureRandom.urlsafe_base64(32))
      end
    end
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    nil
  end
end
