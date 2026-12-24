# frozen_string_literal: true

# Zero-dependency unit test runner (no gems required on the build host).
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

    def run
      failures = []
      @tests.each do |name, blk|
        begin
          Context.new.instance_eval(&blk)
          puts "PASS #{name}"
        rescue Failure, StandardError => e
          failures << [name, e]
          puts "FAIL #{name}: #{e.message}"
        end
      end
      puts "#{@tests.size} tests, #{failures.size} failures"
      exit(failures.empty? ? 0 : 1)
    end
  end
end
