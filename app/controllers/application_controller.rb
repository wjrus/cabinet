class ApplicationController < ActionController::Base
  include AccountAuthentication

  allow_browser versions: :modern
  stale_when_importmap_changes
end
