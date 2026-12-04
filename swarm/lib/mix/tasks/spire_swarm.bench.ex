defmodule Mix.Tasks.SpireSwarm.Bench do
  use Mix.Task

  @shortdoc "Benchmarks native rollouts at 1, 2 and 4 workers"

  @impl Mix.Task
  def run(args) do
    {opts, []} = OptionParser.parse!(args, strict: [out: :string, chunks: :integer])
    chunks = Keyword.get(opts, :chunks, 32)

    unless chunks > 0, do: Mix.raise("--chunks must be positive")
    Mix.Task.run("app.start")
    report = SpireSwarm.Benchmark.run(chunks)

    for {kind, %{native: rows}} <- report, row <- rows do
      Mix.shell().info(
        "#{kind} | #{row.workers} tasks | #{Float.round(row.sims_per_sec, 2)} sims/s | #{Float.round(row.scaling, 2)}x"
      )
    end

    if path = opts[:out], do: File.write!(path, :json.encode(report))
  end
end
