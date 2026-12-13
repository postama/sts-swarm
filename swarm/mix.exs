defmodule SpireSwarm.MixProject do
  use Mix.Project

  def project do
    [
      app: :spire_swarm,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: ["lib"],
      deps: [{:popcorn, "~> 1.0"}]
    ]
  end

  def application do
    [extra_applications: [:crypto], mod: {SpireSwarm.Application, []}]
  end
end
