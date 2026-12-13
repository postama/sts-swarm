defmodule SpireML.Tactical.Benchmark do
  @moduledoc "Seeded tactical turn problems and paired Act I solo combat evaluation via `SpireML.Native`."

  alias SpireML.Native

  @suites [:lethal, :tradeoff, :act_one]

  def suites, do: @suites

  def evaluate(
        suites,
        [first, last],
        policy_mode,
        model_payload,
        search_json,
        limit,
        workers \\ 1
      ) do
    {cfg_json, weights} = model_payload || {"{}", <<>>}
    jobs = for suite <- suites, seed <- first..last, do: {Atom.to_string(suite), seed}

    rows =
      if workers == 1 do
        Enum.flat_map(jobs, fn {suite, seed} ->
          Native.tactical_evaluate_seed_nif(
            suite,
            seed,
            policy_mode,
            cfg_json,
            weights,
            search_json,
            limit
          )
        end)
      else
        jobs
        |> Task.async_stream(
          fn {suite, seed} ->
            Native.tactical_evaluate_seed_nif(
              suite,
              seed,
              policy_mode,
              cfg_json,
              weights,
              search_json,
              limit
            )
          end,
          max_concurrency: workers,
          timeout: :infinity
        )
        |> Enum.flat_map(fn {:ok, group} -> group end)
      end

    summarize_rows(rows)
  end

  def summarize_rows(rows) do
    rows
    |> Enum.group_by(&String.to_existing_atom(&1.suite))
    |> Map.new(fn {suite, group} ->
      variants =
        group
        |> Enum.group_by(&variant_key(suite, &1.variant))
        |> Map.new(fn {variant, subset} -> {variant, summarize(subset)} end)

      {suite, Map.put(summarize_suite(suite, group), :variants, variants)}
    end)
  end

  defp variant_key(:act_one, variant), do: variant
  defp variant_key(_, variant), do: String.to_integer(variant)

  defp summarize_suite(:act_one, group) do
    characters =
      group
      |> Enum.group_by(&String.to_existing_atom(&1.character))
      |> Map.new(fn {character, rows} ->
        {character, summarize_act_one(rows)}
      end)

    Map.put(summarize_act_one(group), :characters, characters)
  end

  defp summarize_suite(_, group), do: summarize(group)

  defp summarize_act_one(group) do
    summary = summarize(group)

    Map.merge(summary, %{
      win_rate: summary.wins / summary.cases,
      mean_hp_fraction: Enum.sum(Enum.map(group, & &1.hp_fraction)) / summary.cases
    })
  end

  defp summarize(group) do
    count = length(group)

    %{
      cases: count,
      successes: Enum.count(group, & &1.success),
      wins: Enum.count(group, & &1.won),
      mean_hp: Enum.sum(Enum.map(group, & &1.hp)) / count,
      mean_loss: Enum.sum(Enum.map(group, & &1.hp_lost)) / count,
      mean_damage: Enum.sum(Enum.map(group, & &1.damage)) / count,
      truncated: Enum.count(group, & &1.truncated)
    }
  end
end
