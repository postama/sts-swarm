defmodule SpireML.MixProject do
  use Mix.Project

  def project do
    [
      app: :spire_ml,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: ["lib", "portable", Path.expand("../swarm/portable", __DIR__)],
      deps: [
        {:spire, path: "../elixir"},
        {:nx, "== 1.0.0"},
        {:axon, "== 0.9.0"},
        {:polaris, "== 0.2.0"},
        {:exla, "== 1.0.0", only: :accelerated},
        # EXLA 1.0's C++ decoder uses the Fine 0.1 API.
        {:fine, "== 0.1.6", only: :accelerated}
      ]
    ]
  end

  def cli,
    do: [
      preferred_envs: [
        "spire.tactical": :accelerated,
        "spire.strategic": :accelerated,
        "spire.export": :accelerated,
        "spire.export_strategic": :accelerated,
        "spire.swarm_learn": :accelerated
      ]
    ]

  def application, do: [extra_applications: [:crypto, :inets, :logger, :public_key, :ssl]]
end
