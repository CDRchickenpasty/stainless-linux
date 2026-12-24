#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "harness"
Dir[File.join(__dir__, "*_test.rb")].sort.each { |f| require f }
MiniHarness.run
