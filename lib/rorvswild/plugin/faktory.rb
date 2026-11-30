# frozen_string_literal: true

module RorVsWild
  module Plugin
    class Faktory
      def self.setup(agent)
        if defined?(::Faktory)
          ::Faktory.configure_worker do |config|
            config.worker_middleware { |chain| chain.add(Faktory) }
          end
        end
      end

      def call(worker_instance, job, &block)
        custom = job["custom"]
        name = (custom && custom["wrapped"]) || job["jobtype"]
        # Faktory omits failure on the first run, then sets failure.retry_count to 0 on the first retry.
        attempt = (failure = job["failure"]) ? failure["retry_count"].to_i + 2 : 1
        RorVsWild.agent.measure_job(name, parameters: job["args"], attempt: attempt, max_attempts: max_attempts(job), &block)
      end

      def max_attempts(job)
        case job["retry"]
        when Integer then job["retry"] > 0 ? job["retry"] + 1 : 1
        when false then 1
        else 26 # Faktory default
        end
      end
    end
  end
end
