module Admin
  class BaseController < ApplicationController
    before_action :no_store, :require_admin
  end
end
