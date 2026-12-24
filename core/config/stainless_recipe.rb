# frozen_string_literal: true

# Stainless Linux · declarative recipe language (build 1).
#
# A strict, Ruby-inspired data language with a fixed grammar, typed values,
# known keys, deterministic export and line-specific diagnostics.
# It NEVER evaluates Ruby, executes commands, expands macros or includes
# files: the parser only accepts the exact forms below and rejects everything
# else with a line-numbered error.
#
#   system "Stainless Linux" do
#     schema 1
#     updates "manual"            # "manual" | "automatic"
#     snapshots true              # true | false
#     automatic_rollback false    # true | false
#     desktop do
#       layout "floating"         # "floating" | "tiling"
#       tiling "optional"         # "optional" | "required" | "off"
#       effects "adaptive"        # "adaptive" | "reduced" | "off"
#     end
#   end

module Stainless
  module Config
    class RecipeError < StandardError
      attr_reader :line, :code

      def initialize(message, line:, code: "syntax")
        @line = line
        @code = code
        super("line #{line}: #{message} [#{code}]")
      end
    end

    class Recipe
      SUPPORTED_SCHEMA = 1
      PRODUCT = "Stainless Linux"
      TOP_KEYS = %w[schema updates snapshots automatic_rollback desktop].freeze
      DESKTOP_KEYS = %w[layout tiling effects].freeze
      ENUMS = {
        "updates" => %w[manual automatic],
        "layout" => %w[floating tiling],
        "tiling" => %w[optional required off],
        "effects" => %w[adaptive reduced off]
      }.freeze
      DEFAULTS = {
        "schema" => 1,
        "updates" => "manual",
        "snapshots" => true,
        "automatic_rollback" => false,
        "desktop" => { "layout" => "floating", "tiling" => "optional", "effects" => "adaptive" }
      }.freeze

      STRING_RE = %r{\A"(?:[^"\\\x00-\x1f]|\\(?:["\\]))*"\z}
      INT_RE = /\A-?\d+\z/
      ASSIGN_RE = /\A([a-z_][a-z0-9_]*) (.+)\z/

      attr_reader :title

      def self.parse(text)
        new.tap { |r| r.send(:parse!, text) }
      end

      # Full effective state with defaults applied (what the system would use).
      def effective
        state = Marshal.load(Marshal.dump(DEFAULTS))
        @values.each { |k, v| state[k] = v unless k == "desktop" }
        state["desktop"] = DEFAULTS["desktop"].merge(@desktop)
        state
      end

      # Canonical, deterministic text for the effective state.
      def export
        e = effective
        [
          "system \"#{PRODUCT}\" do",
          "  schema #{e['schema']}",
          "  updates \"#{e['updates']}\"",
          "  snapshots #{e['snapshots']}",
          "  automatic_rollback #{e['automatic_rollback']}",
          "  desktop do",
          "    layout \"#{e['desktop']['layout']}\"",
          "    tiling \"#{e['desktop']['tiling']}\"",
          "    effects \"#{e['desktop']['effects']}\"",
          "  end",
          "end"
        ].join("\n") + "\n"
      end

      private

      def parse!(text)
        raise RecipeError.new("recipe must be text", line: 1, code: "type") unless text.is_a?(String)

        lines = text.split(/\r?\n/, -1)
        lines.pop if lines.last == ""
        @values = {}
        @desktop = {}
        @seen = {}
        @title = nil
        @header_line = nil
        @desktop_line = nil
        scopes = [:doc]
        lines.each_with_index { |raw, i| step(raw, i + 1, scopes) }

        case scopes.last
        when :doc
          if @header_line.nil?
            err(1, "empty recipe: expected `system \"#{PRODUCT}\" do`", "missing-root")
          end
        when :top
          err(lines.size, "unexpected end of file: missing `end` for `system` opened at line #{@header_line}", "unterminated")
        when :desktop
          err(lines.size, "unexpected end of file: missing `end` for `desktop` opened at line #{@desktop_line}", "unterminated")
        end
        unless @seen.key?("schema")
          err(@header_line || 1, "missing required key `schema`", "missing-key")
        end
        self
      end

      def step(raw, ln, scopes)
        if raw.include?("\t")
          err(ln, "tab character is not allowed (use 2 spaces per level)", "syntax")
        end
        indent = raw.length - raw.lstrip.length
        body = raw[indent..] || ""
        return if body.empty? || body.start_with?("#")

        scope = scopes.last
        closing = (body == "end")
        if closing && scope == :doc
          err(ln, "unexpected `end`", "syntax")
        end
        expected =
          if closing
            # `end` aligns with the line that opened its block.
            case scope
            when :top then 0
            when :desktop then 2
            end
          else
            case scope
            when :doc then 0
            when :top then 2
            when :desktop then 4
            end
          end
        if indent != expected
          err(ln, "indentation must be #{expected} spaces here (found #{indent})", "indentation")
        end

        case scope
        when :doc
          if @header_line.nil?
            m = /\Asystem "([^"\\]*)" do\z/.match(body)
            unless m
              err(ln, "expected `system \"#{PRODUCT}\" do`", "syntax")
            end
            if m[1] != PRODUCT
              err(ln, "root system must be named \"#{PRODUCT}\" (found \"#{m[1]}\")", "product")
            end
            @title = m[1]
            @header_line = ln
            scopes << :top
          else
            err(ln, "unexpected content after the closing `end`", "syntax")
          end
        when :top
          if body == "end"
            scopes.pop
          elsif (m = /\A([a-z_][a-z0-9_]*) do\z/.match(body))
            key = m[1]
            err(ln, "unknown block `#{key}` (only `desktop` is allowed here)", "unknown-key") unless key == "desktop"
            err(ln, "duplicate `desktop` block (first at line #{@desktop_line})", "duplicate-key") if @desktop_line
            @desktop_line = ln
            scopes << :desktop
          elsif (m = ASSIGN_RE.match(body))
            assign_root(m[1], m[2], ln)
          else
            err(ln, "unrecognized syntax: #{body}", "syntax")
          end
        when :desktop
          if body == "end"
            scopes.pop
          elsif ASSIGN_RE.match?(body)
            m = ASSIGN_RE.match(body)
            assign_desktop(m[1], m[2], ln)
          else
            err(ln, "unrecognized syntax in desktop block: #{body}", "syntax")
          end
        end
      end

      def assign_root(key, raw, ln)
        unless TOP_KEYS.include?(key)
          err(ln, "unknown key `#{key}` (known keys: #{TOP_KEYS.join(', ')})", "unknown-key")
        end
        if key == "desktop"
          err(ln, "`desktop` is a block: write `desktop do`", "syntax")
        end
        err(ln, "duplicate key `#{key}` (first at line #{@seen[key]})", "duplicate-key") if @seen.key?(key)
        val = literal(raw, ln)
        case key
        when "schema"
          err(ln, "`schema` must be an integer", "type") unless val.is_a?(Integer)
          unless val == SUPPORTED_SCHEMA
            err(ln, "unsupported schema #{val}; this build supports schema #{SUPPORTED_SCHEMA}", "unsupported-schema")
          end
        when "updates"
          enum!(key, val, ln)
        when "snapshots", "automatic_rollback"
          err(ln, "`#{key}` must be true or false", "type") unless val == true || val == false
        end
        @values[key] = val
        @seen[key] = ln
      end

      def assign_desktop(key, raw, ln)
        unless DESKTOP_KEYS.include?(key)
          err(ln, "unknown key `#{key}` in desktop block (known keys: #{DESKTOP_KEYS.join(', ')})", "unknown-key")
        end
        full = "desktop.#{key}"
        err(ln, "duplicate key `#{key}` in desktop block", "duplicate-key") if @seen.key?(full)
        val = literal(raw, ln)
        enum!(key, val, ln)
        @desktop[key] = val
        @seen[full] = ln
      end

      def enum!(key, val, ln)
        err(ln, "`#{key}` must be a quoted string", "type") unless val.is_a?(String)
        allowed = ENUMS.fetch(key)
        unless allowed.include?(val)
          err(ln, "invalid value #{val.inspect} for `#{key}` (allowed: #{allowed.join(', ')})", "enum")
        end
      end

      def literal(raw, ln)
        if raw == "true"
          true
        elsif raw == "false"
          false
        elsif INT_RE.match?(raw)
          Integer(raw, 10)
        elsif STRING_RE.match?(raw)
          raw[1..-2].gsub(/\\(["\\])/, '\1')
        else
          err(ln, "invalid value #{raw.inspect} (expected a quoted string, integer, true or false)", "syntax")
        end
      end

      def err(ln, message, code)
        raise RecipeError.new(message, line: ln, code: code)
      end
    end
  end
end
