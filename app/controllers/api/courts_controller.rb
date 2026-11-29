module Api
  # GET /api/courts?state=&day=&time=&lights=1&parking=1
  class CourtsController < BaseController
    def index
      render json: Rally::Courts.api(Rally::Filters.parse(params), Rally::Clock.now)
    end
  end
end
