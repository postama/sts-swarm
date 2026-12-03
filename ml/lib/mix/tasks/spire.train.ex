defmodule Mix.Tasks.Spire.Train do
  use Mix.Task
  @shortdoc "Runs the Phase 0 train command"

  @impl Mix.Task
  def run(args), do: SpireML.CLI.run(:train, args)
end
