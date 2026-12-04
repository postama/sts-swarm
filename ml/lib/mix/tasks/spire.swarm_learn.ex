defmodule Mix.Tasks.Spire.SwarmLearn do
  use Mix.Task
  @shortdoc "Train with EXLA on verified browser Tactical experience and publish the next model"

  @impl Mix.Task
  def run(args) do
    {options, []} =
      OptionParser.parse!(args,
        strict: [
          manifest_id: :string,
          room: :string,
          admin: :string,
          store: :string,
          checkpoint: :string,
          root: :string,
          out: :string,
          epochs: :integer
        ]
      )

    for option <- [:manifest_id, :room, :admin, :store, :checkpoint], !options[option] do
      Mix.raise("--#{option |> Atom.to_string() |> String.replace("_", "-")} is required")
    end

    if options[:epochs] && options[:epochs] < 1, do: Mix.raise("--epochs must be positive")

    Mix.Task.run("app.start")
    options |> SpireML.SwarmLearner.run() |> JSON.encode!() |> Mix.shell().info()
  end
end
