Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.script_src :self
    policy.img_src :self, :blob, :data, "https://coverartarchive.org", "https://archive.org", "https://*.archive.org", "https://i.discogs.com",
      "https://lh3.googleusercontent.com", "https://lh4.googleusercontent.com", "https://lh5.googleusercontent.com", "https://lh6.googleusercontent.com"
    policy.object_src :none
    policy.base_uri :none
    policy.form_action :self, "https://accounts.google.com"
    policy.frame_ancestors :none
  end

  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
  config.content_security_policy_nonce_auto = true
end
