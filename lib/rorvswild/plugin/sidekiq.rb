# frozen_string_literal: true

module RorVsWild
  module Plugin
    class Sidekiq
      INTERNAL_EXCEPTIONS = ["Sidekiq::JobRetry::Handled", "Sidekiq::JobRetry::Skip"]

      def self.setup(agent)
        if defined?(::Sidekiq)
          ::Sidekiq.configure_server do |config|
            config.server_middleware { |chain| chain.add(Sidekiq) }
          end
          # Prevent RailsError plugin from sending internal Sidekiq exceptions captured by ActiveSupport::ErrorReporter.
          agent.config[:ignore_exceptions].concat(INTERNAL_EXCEPTIONS)
        end
      end

      def call(worker, item, queue, &block)
        # Wrapped contains the real class name of the ActiveJob wrapper
        name = item["wrapped"] || item["class"]
        # Sidekiq omits retry_count on the first run, then sets it to 0 on the first retry.
        attempt = item.key?("retry_count") ? item["retry_count"].to_i + 2 : 1
        RorVsWild.agent.measure_job(name, parameters: item["args"], attempt: attempt, max_attempts: max_attempts(item)) do
          RorVsWild::Section.measure do |section|
            section.commands << "#{name}#perform"
            if perform_method = worker.method(:perform)
              section.file, section.line = worker.method(:perform).source_location
              section.file = RorVsWild.agent.locator.relative_path(section.file)
            end
            block.call
          end
        end
      end

      # Total attempts = retries + 1 (initial run). retry: false/0 => 1 attempt.
      def max_attempts(item)
        case item["retry"]
        when Integer then item["retry"] > 0 ? item["retry"] + 1 : 1
        when false then 1
        else (sidekiq_default_max_retries || 25) + 1 # Sidekiq default is 25
        end
      end

      def sidekiq_default_max_retries
        if ::Sidekiq.respond_to?(:default_configuration)
          ::Sidekiq.default_configuration[:max_retries]
        elsif ::Sidekiq.respond_to?(:options)
          ::Sidekiq.options[:max_retries]
        end
      end
    end
  end
end
