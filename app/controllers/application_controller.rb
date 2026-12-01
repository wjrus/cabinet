class ApplicationController < ActionController::Base
  include AdminAuthentication

  allow_browser versions: :modern
  stale_when_importmap_changes
end
