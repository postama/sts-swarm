defmodule SpireSwarm.Benchmark do
  @moduledoc false

  alias SpireSwarm.Rollout

  @workers [1, 2, 4]

  def run(chunk_total \\ 32) do
    Map.new([combat: 64, run: 16], fn {kind, chunk_size} ->
      chunks =
        for index <- 0..(chunk_total - 1) do
          {101 + index * chunk_size, chunk_size}
        end

      Rollout.run_chunk(kind, 1, 2)

      [{reference, first} | rest] =
        Enum.map(@workers, fn workers -> measure(kind, chunks, workers) end)

      measurements =
        Enum.map([{reference, first} | rest], fn {results, measurement} ->
          if results != reference, do: raise("native parity failure for #{kind}")
          Map.put(measurement, :scaling, measurement.sims_per_sec / first.sims_per_sec)
        end)

      {kind,
       %{
         chunks:
           Enum.zip_with(chunks, reference, fn {start, count}, result ->
             %{start: start, count: count, result: result}
           end),
         native: measurements
       }}
    end)
  end

  defp measure(kind, chunks, workers) do
    {elapsed, results} =
      :timer.tc(fn ->
        chunks
        |> Task.async_stream(
          fn {start, count} -> Rollout.run_chunk(kind, start, count) end,
          max_concurrency: workers,
          timeout: :infinity
        )
        |> Enum.map(fn {:ok, result} -> result end)
      end)

    count = Enum.sum_by(chunks, &elem(&1, 1))

    {results,
     %{workers: workers, seconds: elapsed / 1_000_000, sims_per_sec: count * 1_000_000 / elapsed}}
  end
end
