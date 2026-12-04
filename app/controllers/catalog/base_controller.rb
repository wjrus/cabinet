module Catalog
  class BaseController < ApplicationController
    before_action :no_store, :require_account
  end
end
