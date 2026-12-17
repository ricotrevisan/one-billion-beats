defmodule Beats.MixProject do
  use Mix.Project

  def project do
    [
      app: :beats,
      version: "0.1.0",
      elixir: "~> 1.17",
      deps: deps(),
      aliases: [
        setup: ["deps.get", "compile"],
        check: ["format --check-formatted", "compile --warnings-as-errors", "test"]
      ]
    ]
  end

  def cli, do: [preferred_envs: [check: :test]]
  def application, do: [mod: {Beats.Application, []}, extra_applications: [:logger, :crypto]]

  defp deps do
    [
      {:phoenix, "~> 1.8.0"},
      {:phoenix_live_view, "~> 1.2.17"},
      {:phoenix_html, "~> 4.0"},
      {:bandit, "~> 1.0"},
      {:dstar, "~> 1.0.0-rc.2"},
      {:jason, "~> 1.4"},
      {:makeup, "~> 1.2", runtime: false},
      {:makeup_elixir, "~> 1.0", runtime: false},
      {:req, "~> 0.7.0", only: :test}
    ]
  end
end
