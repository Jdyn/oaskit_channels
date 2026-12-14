defmodule OaskitChannels.MixProject do
  use Mix.Project

  def project do
    [
      app: :oaskit_channels,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      aliases: aliases(),
      description:
        "Phoenix channels declared with JSV schemas: routing, validation, OpenAPI components and test helpers.",
      package: [licenses: ["Apache-2.0"]]
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  def cli do
    [preferred_envs: [check: :test]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:phoenix, "~> 1.8"},
      {:jsv, "~> 0.26"},
      {:spark, "~> 2.7"},
      {:oaskit, "~> 0.17"},
      {:jason, "~> 1.4", optional: true},
      {:sourceror, "~> 1.8", only: [:dev, :test], runtime: false},
      {:styler, "~> 1.12", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7.19", only: [:dev, :test], runtime: false},
      {:ex_dna, "~> 1.5", only: [:dev, :test], runtime: false},
      {:ex_slop, "~> 0.4", only: [:dev, :test], runtime: false},
      {:oeditus_credo, "~> 0.11", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get"],
      check: [
        "compile --warnings-as-errors",
        "format --check-formatted",
        "credo --strict",
        "spark.formatter --extensions OaskitChannels.Dsl --check"
      ]
    ]
  end
end
