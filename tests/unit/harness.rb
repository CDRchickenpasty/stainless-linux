# frozen_string_literal: true

# Zero-dependency unit test runner (no gems required on the build host).
require "fileutils"
require "json"

module MiniHarness
  class Failure < StandardError; end

  class Context
    def assert(cond, msg = "assertion failed")
      raise Failure, msg unless cond
    end

    def assert_equal(expected, actual, msg = nil)
      return if expected == actual
      raise Failure, (msg || "expected #{expected.inspect}, got #{actual.inspect}")
    end

    def assert_includes(haystack, needle)
      return if haystack.to_s.include?(needle)
      raise Failure, "expected #{haystack.inspect} to include #{needle.inspect}"
    end

    def assert_raises(klass)
      yield
      raise Failure, "expected #{klass} to be raised, nothing was raised"
    rescue klass => e
      e
    end
  end

  @tests = []

  class << self
    attr_reader :tests

    def test(name, &blk)
      @tests << [name, blk]
    end

    def write_report(results)
      dir = File.join(ENV.fetch("OUT", "out"), "reports", "tests")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "unit.json"), JSON.pretty_generate({
        "schema" => 1,
        "test_id" => "unit",
        "result" => results.all? { |r| r["result"] == "PASS" } ? "PASS" : "FAIL",
        "timestamp_utc" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "environment" => { "ruby" => RUBY_VERSION },
        "tests" => results
      }) + "\n")
    rescue StandardError => e
      warn "unit report write failed: #{e.message}"
    end

    def run
      failures = []
      results = []
      @tests.each do |name, blk|
        begin
          Context.new.instance_eval(&blk)
          results << { "name" => name, "result" => "PASS" }
          puts "PASS #{name}"
        rescue Failure, StandardError => e
          results << { "name" => name, "result" => "FAIL", "error" => e.message }
          failures << [name, e]
          puts "FAIL #{name}: #{e.message}"
        end
      end
      write_report(results)
      puts "#{@tests.size} tests, #{failures.size} failures"
      exit(failures.empty? ? 0 : 1)
    end
  end
end
