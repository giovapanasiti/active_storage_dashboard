# frozen_string_literal: true

module ActiveStorageDashboard
  class BlobsController < ApplicationController
    def index
      @blobs = ActiveStorage::Blob.order(created_at: :desc)

      # Get filter dropdown options
      @content_types = ActiveStorage::Blob.distinct.pluck(:content_type).compact.sort
      @service_names = ActiveStorage::Blob.distinct.pluck(:service_name).compact.sort

      # Apply filters
      @blobs = BlobFilter.new(@blobs, params).apply

      # Pagination after filters
      @total_count = @blobs.count
      @blobs = paginate(@blobs)
    end

    def show
      @blob = ActiveStorage::Blob.find(params[:id])
      @attachments = @blob.attachments
      @variant_records = defined?(ActiveStorage::VariantRecord) ? @blob.variant_records : []
    end
    
    def download
      @blob = ActiveStorage::Blob.find(params[:id])
      
      # Determine the disposition (inline for preview, attachment for download)
      # Params can be route params or query params
      requested_disposition = params[:disposition].to_s == 'inline' ? 'inline' : 'attachment'
      content_type, disposition = serving_type_and_disposition(@blob, requested_disposition)

      # Stored files are user content: never let one run as a page on this origin
      response.headers['Content-Security-Policy'] = 'sandbox'
      
      # Different approaches depending on Rails version
      if @blob.respond_to?(:open)
        # Rails 6.0+: Use the open method to get the file
        begin
          @blob.open do |file|
            send_data file.read, 
                      filename: @blob.filename.to_s, 
                      type: content_type, 
                      disposition: disposition
          end
        rescue => e
          Rails.logger.error("Failed to download blob: #{e.message}")
          redirect_to blob_path(@blob), alert: "Download failed: #{e.message}"
        end
      elsif @blob.respond_to?(:download)
        # Alternative approach: Use the download method
        begin
          send_data @blob.download, 
                    filename: @blob.filename.to_s, 
                    type: content_type, 
                    disposition: disposition
        rescue => e
          Rails.logger.error("Failed to download blob: #{e.message}")
          redirect_to blob_path(@blob), alert: "Download failed: #{e.message}"
        end
      else
        # Fallback: Redirect to main app blob path
        redirect_to main_app.rails_blob_path(@blob, disposition: disposition)
      end
    end

    private

    # Serve blobs the way Active Storage's own controllers do: content types it
    # considers unsafe (HTML, SVG, XML, JavaScript, ...) are sent as binary
    # attachments, and only its inline-safe types may be shown inline.
    def serving_type_and_disposition(blob, requested_disposition)
      if blob.respond_to?(:content_type_for_serving)
        [blob.content_type_for_serving, (blob.forced_disposition_for_serving || requested_disposition).to_s]
      elsif ActiveStorage.content_types_to_serve_as_binary.include?(blob.content_type)
        ['application/octet-stream', 'attachment']
      else
        [blob.content_type || 'application/octet-stream', requested_disposition]
      end
    end
  end
end 