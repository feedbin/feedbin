module Api
  module V3
    module Imports
      # How far an import has got, as counts: one grouped count, so an app can ask every second while the import
      # runs and fetch the whole import only when its failures change or it's done. Its ETag is the counts', so an
      # unchanged answer is a 304.
      class ProgressesController < ApiController
        def show
          import = @user.imports.find(params[:import_id])
          tally = import.import_items.group(:status).count.transform_keys(&:to_s)
          counts = ImportSerializer.counts(tally)
          data = {
            object: "import_progress",
            id: import.id,
            status: counts[:pending] > 0 ? "pending" : "complete",
            counts: counts
          }
          return unless stale?(etag: digest(data))
          render json: data
        end
      end
    end
  end
end
