defmodule OaskitChannels.PurityTest do
  use ExUnit.Case, async: true

  @application Enum.join(["Ty", "per"])
  @pattern Regex.compile!(@application, "i")
  @outside ~r{\.\./\.\.|apps/}

  test "no library file names the application that consumes it" do
    files =
      Enum.flat_map(["lib", "config", "test"], &Path.wildcard("#{&1}/**/*.{ex,exs,json}")) ++
        ["mix.exs", "usage-rules.md", "AGENTS.md"]

    assert "lib/oaskit_channels/channel.ex" in files
    assert "test/oaskit_channels/purity_test.exs" in files
    assert Enum.filter(files, &(File.read!(&1) =~ @pattern)) == []
  end

  test "no library file reaches outside the package" do
    files = Enum.flat_map(["lib", "config"], &Path.wildcard("#{&1}/**/*.{ex,exs}")) ++ ["mix.exs"]

    outside = Enum.filter(files, &(File.read!(&1) =~ @outside))

    assert outside == [],
           "the library builds from its own directory alone, so Hex can publish it unchanged: #{inspect(outside)}"
  end

  test "the outside rule catches a path above the package and passes a relative one inside it" do
    assert "../../apps/server/mix.exs" =~ @outside
    assert ~s(path: "apps/server") =~ @outside
    refute ~s|Path.wildcard("test/support/**/*.ex")| =~ @outside
  end
end
