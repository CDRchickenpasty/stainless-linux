# frozen_string_literal: true

require_relative "harness"
require_relative "../../core/config/stainless_recipe"

module RecipeFixtures
  R = Stainless::Config::Recipe

  FIXTURE = <<~RECIPE
    system "Stainless Linux" do
      schema 1
      updates "manual"
      snapshots true
      automatic_rollback false
      desktop do
        layout "floating"
        tiling "optional"
        effects "adaptive"
      end
    end
  RECIPE
end

MiniHarness.test "recipe: parses the specification fixture" do
  r = RecipeFixtures::R.parse(RecipeFixtures::FIXTURE)
  assert_equal "Stainless Linux", r.title
  e = r.effective
  assert_equal 1, e["schema"]
  assert_equal "manual", e["updates"]
  assert_equal true, e["snapshots"]
  assert_equal false, e["automatic_rollback"]
  assert_equal({ "layout" => "floating", "tiling" => "optional", "effects" => "adaptive" }, e["desktop"])
end

MiniHarness.test "recipe: export is canonical and round-trips" do
  r = RecipeFixtures::R.parse(RecipeFixtures::FIXTURE)
  assert_equal RecipeFixtures::FIXTURE, r.export
  again = RecipeFixtures::R.parse(r.export)
  assert_equal r.export, again.export
  assert_equal r.effective, again.effective
end

MiniHarness.test "recipe: defaults apply and export deterministically regardless of key order" do
  a = RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\nend\n")
  b = RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  automatic_rollback false\n  snapshots true\n  schema 1\nend\n")
  assert_equal a.export, b.export
  assert_equal RecipeFixtures::R.parse(a.export).effective, a.effective
  assert_equal "manual", a.effective["updates"]
  assert_equal "floating", a.effective["desktop"]["layout"]
  assert_equal false, a.effective["automatic_rollback"]
end

MiniHarness.test "recipe: comments and blank lines are allowed" do
  text = "# header\n\nsystem \"Stainless Linux\" do\n  # comment\n  schema 1\n\nend\n"
  assert_equal 1, RecipeFixtures::R.parse(text).effective["schema"]
end

MiniHarness.test "recipe: unknown key reports its line" do
  text = "system \"Stainless Linux\" do\n  schema 1\n  snpashots true\nend\n"
  e = assert_raises(Stainless::Config::RecipeError) { RecipeFixtures::R.parse(text) }
  assert_equal 3, e.line
  assert_equal "unknown-key", e.code
  assert_includes e.message, "line 3"
end

MiniHarness.test "recipe: unknown block and nested blocks are rejected" do
  e1 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  shell do\n  end\nend\n")
  end
  assert_equal 2, e1.line
  assert_equal "unknown-key", e1.code
  e2 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\n  desktop do\n    nested do\n    end\n  end\nend\n")
  end
  assert_equal 4, e2.line
end

MiniHarness.test "recipe: unsupported schema is a typed error on its line" do
  e = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 2\nend\n")
  end
  assert_equal "unsupported-schema", e.code
  assert_equal 2, e.line
  assert_includes e.message, "supports schema 1"
end

MiniHarness.test "recipe: wrong types are rejected, never coerced" do
  text = "system \"Stainless Linux\" do\n  schema 1\n  snapshots \"true\"\nend\n"
  e = assert_raises(Stainless::Config::RecipeError) { RecipeFixtures::R.parse(text) }
  assert_equal "type", e.code
  assert_equal 3, e.line
  e2 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema \"1\"\nend\n")
  end
  assert_equal "type", e2.code
  e3 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\n  automatic_rollback yes\nend\n")
  end
  assert_equal "syntax", e3.code
end

MiniHarness.test "recipe: enums are enforced" do
  e = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\n  updates \"daily\"\nend\n")
  end
  assert_equal "enum", e.code
  assert_equal 3, e.line
  e2 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\n  desktop do\n    layout \"mosaic\"\n  end\nend\n")
  end
  assert_equal "enum", e2.code
  assert_equal 4, e2.line
end

MiniHarness.test "recipe: duplicate keys and duplicate desktop blocks are rejected" do
  e = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\n  schema 1\nend\n")
  end
  assert_equal "duplicate-key", e.code
  assert_equal 3, e.line
  e2 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\n  desktop do\n  end\n  desktop do\n  end\nend\n")
  end
  assert_equal "duplicate-key", e2.code
end

MiniHarness.test "recipe: missing end, missing schema and missing root are diagnosed" do
  e = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\n")
  end
  assert_equal "unterminated", e.code
  e2 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\nend\n")
  end
  assert_equal "missing-key", e2.code
  e3 = assert_raises(Stainless::Config::RecipeError) { RecipeFixtures::R.parse("") }
  assert_equal "missing-root", e3.code
end

MiniHarness.test "recipe: bad indentation, tabs and trailing content are rejected" do
  e = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n    schema 1\nend\n")
  end
  assert_equal "indentation", e.code
  assert_equal 2, e.line
  e2 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n\tschema 1\nend\n")
  end
  assert_equal "syntax", e2.code
  e3 = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Stainless Linux\" do\n  schema 1\nend\nschema 1\n")
  end
  assert_equal 4, e3.line
end

MiniHarness.test "recipe: no code evaluation, interpolation or command syntax" do
  evil = [
    "system(\"echo pwned\") do\nend\n",
    "system \"Stainless Linux\" do\n  schema 1\n  updates \"manual\\n  system('id')\"\nend\n",
    "system \"Stainless Linux\" do\n  schema BACKTICKS\nend\n",
    "system \"Stainless Linux\" do\n  schema ${ENV['HOME']}\nend\n",
    "system \"Stainless Linux\" do\n  schema 1\n  include \"/etc/passwd\"\nend\n"
  ]
  evil.each do |text|
    e = assert_raises(Stainless::Config::RecipeError) { RecipeFixtures::R.parse(text) }
    assert e.message.start_with?("line "), "diagnostic must carry a line number: #{e.message}"
  end
  # The product name is fixed; another root name is refused.
  e = assert_raises(Stainless::Config::RecipeError) do
    RecipeFixtures::R.parse("system \"Other\" do\n  schema 1\nend\n")
  end
  assert_equal "product", e.code
end
