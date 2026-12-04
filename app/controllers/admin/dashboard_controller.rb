module Admin
  class DashboardController < BaseController
    def show
      @account_count = CatalogAccount.count
      @collection_count = Collection.count
      @public_collection_count = Collection.visibility_public.count
    end
  end
end
