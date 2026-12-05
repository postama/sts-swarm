defmodule SpireTactical.Timing do
  @moduledoc false

  def capture(work) do
    previous = Process.put(__MODULE__, %{})
    started = System.monotonic_time()

    try do
      result = work.()
      {result, Map.put(Process.get(__MODULE__), :wall_ms, elapsed_ms(started))}
    after
      if previous, do: Process.put(__MODULE__, previous), else: Process.delete(__MODULE__)
    end
  end

  def measure(category, work) do
    case Process.get(__MODULE__) do
      times when is_map(times) ->
        Process.put(__MODULE__, :measuring)
        started = System.monotonic_time()

        try do
          result = work.()
          duration = elapsed_ms(started)
          Process.put(__MODULE__, accumulate(times, category, duration))
          result
        catch
          kind, reason ->
            Process.put(__MODULE__, times)
            :erlang.raise(kind, reason, __STACKTRACE__)
        end

      _ ->
        work.()
    end
  end

  def add(category, amount) do
    if is_map(times = Process.get(__MODULE__)) do
      Process.put(__MODULE__, accumulate(times, category, amount))
    end

    :ok
  end

  # Nested work is attributed to its outer category, so the total is exclusive.
  defp accumulate(times, {total, detail}, amount) do
    times |> accumulate(total, amount) |> accumulate(detail, amount)
  end

  defp accumulate(times, category, amount),
    do: Map.update(times, category, amount, &(&1 + amount))

  defp elapsed_ms(started),
    do: System.convert_time_unit(System.monotonic_time() - started, :native, :microsecond) / 1000
end
