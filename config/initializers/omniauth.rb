OmniAuth.config.allowed_request_methods = [ :post ]
OmniAuth.config.failure_raise_out_environments = []

credentials = ENV.values_at("GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET")
if credentials.all?(&:present?) || Rails.env.test?
  Rails.application.config.middleware.use OmniAuth::Builder do
    provider :google_oauth2, *credentials,
      scope: "openid,email,profile",
      access_type: "online",
      prompt: "select_account",
      pkce: true,
      origin_param: false,
      overridable_authorize_options: []
  end
end
