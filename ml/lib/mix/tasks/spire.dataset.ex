defmodule Mix.Tasks.Spire.Dataset do
  use Mix.Task
  @shortdoc "Runs the Phase 0 dataset command"

  @impl Mix.Task
  def run(args), do: SpireML.CLI.run(:dataset, args)
end
