class GoogleSignIn
  def self.configured?
    ENV["GOOGLE_CLIENT_ID"].present? && ENV["GOOGLE_CLIENT_SECRET"].present?
  end

  def self.password_enabled?
    ENV["GOOGLE_CLIENT_ID"].blank? && ENV["GOOGLE_CLIENT_SECRET"].blank?
  end

  def self.allowed_email?(email)
    admin_emails.include?(email.to_s.downcase)
  end

  def self.admin_emails
    ENV.fetch("CABINET_ADMIN_EMAILS", "").split(",").filter_map { |entry| entry.strip.downcase.presence }.uniq
  end

  def self.authenticate(auth)
    return unless configured? && auth.is_a?(Hash) && auth["provider"] == "google_oauth2"

    claims = auth.dig("extra", "raw_info")
    subject = auth["uid"]
    return unless claims.is_a?(Hash) && claims["email_verified"] == true && claims["sub"] == subject
    return unless subject.is_a?(String) && subject.match?(/\A[!-~]{1,255}\z/)
    return unless claims["email"].is_a?(String)

    email = claims["email"].strip.downcase
    return unless email.length <= 254 && URI::MailTo::EMAIL_REGEXP.match?(email)

    # Workspace and Gmail addresses are managed by Google. A verified external
    # address does not establish that the Google account still owns that mailbox.
    managed_email = email.end_with?("@gmail.com") || (claims["hd"].is_a?(String) && claims["hd"].present?)
    avatar_url = claims["picture"]
    avatar_url = nil unless CatalogAccount.trusted_google_avatar_url?(avatar_url)
    name = claims["name"]
    display_name = name.gsub(/[[:cntrl:]]/, " ").squish.first(CatalogAccount::DISPLAY_NAME_LIMIT).presence if name.is_a?(String)

    CatalogAccount.transaction do
      account = CatalogAccount.lock.find_by(google_subject: subject)
      if !account && managed_email && allowed_email?(email)
        account = CatalogAccount.lock.find_by(email: email, google_subject: nil)
      end
      account ||= CatalogAccount.new(password: SecureRandom.urlsafe_base64(32))
      account.assign_attributes(email: email, google_subject: subject, google_managed_email: managed_email,
        display_name: display_name, google_avatar_url: avatar_url)
      account.save! if account.changed?
      account
    end
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    nil
  end
end
