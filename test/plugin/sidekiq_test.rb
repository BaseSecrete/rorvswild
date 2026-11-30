require File.expand_path("#{File.dirname(__FILE__)}/../helper")

require "sidekiq"
require "sidekiq/testing"

class RorVsWild::Plugin::SidekiqTest < Minitest::Test
  include RorVsWild::AgentHelper

  Sidekiq::Testing.server_middleware do |chain|
    chain.add(RorVsWild::Plugin::Sidekiq)
  end

  class SampleJob
    include ::Sidekiq::Worker

    # SampleSidekiqJob.perform_async(1)
    def perform(arg)
      raise "Exception" unless arg
    end
  end

  def test_callback
    agent.expects(:queue_job)
    Sidekiq::Testing.inline! { SampleJob.perform_async(1) }
    assert_equal("RorVsWild::Plugin::SidekiqTest::SampleJob", agent.current_execution.name)
    assert_equal(1, current_user_sections.size)
    assert_equal("RorVsWild::Plugin::SidekiqTest::SampleJob#perform", current_user_sections[0].command)
  end

  def test_callback_on_exception
    agent.expects(:queue_job)
    Sidekiq::Testing.inline! { SampleJob.perform_async(false) }
  rescue
  ensure
    assert_equal([false], agent.current_execution.error.as_json[:parameters])
    sections = current_user_sections
    assert_equal(1, sections.size)
    assert_equal("RorVsWild::Plugin::SidekiqTest::SampleJob#perform", sections[0].command)
    assert(agent.current_execution.runtime > 0)
  end

  def test_attempt_threshold_mutes_first_attempt
    @agent = initialize_agent(job_attempt_threshold: {SampleJob.name => 2})
    agent.expects(:queue_job)
    middleware = RorVsWild::Plugin::Sidekiq.new
    item = {"class" => SampleJob.name, "args" => [false]}
    assert_raises { middleware.call(SampleJob.new, item, "default") { raise "boom" } }
    refute(agent.current_execution.error)
  end

  def test_attempt_threshold_mutes_early_retries
    @agent = initialize_agent(job_attempt_threshold: {SampleJob.name => 3})
    agent.expects(:queue_job)
    middleware = RorVsWild::Plugin::Sidekiq.new
    item = {"class" => SampleJob.name, "args" => [false], "retry_count" => 0}
    assert_raises { middleware.call(SampleJob.new, item, "default") { raise "boom" } }
    refute(agent.current_execution.error)
  end

  def test_attempt_threshold_reports_when_reached
    @agent = initialize_agent(job_attempt_threshold: {SampleJob.name => 3})
    agent.expects(:queue_job)
    middleware = RorVsWild::Plugin::Sidekiq.new
    item = {"class" => SampleJob.name, "args" => [false], "retry_count" => 1}
    assert_raises { middleware.call(SampleJob.new, item, "default") { raise "boom" } }
    assert(agent.current_execution.error)
  end

  def test_attempt_threshold_skipped_when_retry_disabled
    @agent = initialize_agent(job_attempt_threshold: {SampleJob.name => 5})
    agent.expects(:queue_job)
    middleware = RorVsWild::Plugin::Sidekiq.new
    item = {"class" => SampleJob.name, "args" => [false], "retry" => false}
    assert_raises { middleware.call(SampleJob.new, item, "default") { raise "boom" } }
    assert(agent.current_execution.error)
  end

  def test_attempt_threshold_capped_at_final_attempt
    @agent = initialize_agent(job_attempt_threshold: {SampleJob.name => 10})
    agent.expects(:queue_job)
    middleware = RorVsWild::Plugin::Sidekiq.new
    # retry: 2 => 3 total attempts; final attempt has retry_count 1
    item = {"class" => SampleJob.name, "args" => [false], "retry" => 2, "retry_count" => 1}
    assert_raises { middleware.call(SampleJob.new, item, "default") { raise "boom" } }
    assert(agent.current_execution.error)
  end
end

