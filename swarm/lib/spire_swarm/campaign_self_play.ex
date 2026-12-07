defmodule SpireSwarm.CampaignSelfPlay do
  @moduledoc "Deterministic Acts I–III self-play with callback-driven policy/value inference."

  alias Spire.State
  alias Spire.Content.BoardGame.Potions
  alias SpireML.Strategic.Runner
  alias SpireSwarm.{Experience, Rollout, Tactical, Trace}
  alias SpireTactical.RunFeatures

  @limit 2_000
  @combat_limit 150
  @acts %{exordium: 1, city: 2, beyond: 3}

  @empty_combat_stats %{combats: 0, combat_wins: 0, combat_hp: 0, combat_deck_size: 0}

  def play(seed, strategic, tactical, options, observer \\ nil) do
    {result, _, entries} = run(seed, nil, nil, strategic, tactical, options, observer)
    {result, episode(seed, result, entries)}
  end

  def segment(seed, checkpoint, strategic, tactical, options, observer) do
    {state, dictionary, totals} = checkpoint || {nil, nil, @empty_combat_stats}

    {result, dictionary, entries} =
      run(seed, state, dictionary, strategic, tactical, options, observer)

    {records, reply} =
      case result do
        {:continue, state} ->
          {records, state} = Runner.drain(state)
          {floors, state} = drain_trace(state, observer)
          checkpoint = {state, dictionary, combat_stats(records.combats, totals)}
          {records, %{checkpoint: checkpoint, floors: floors}}

        result ->
          summary = summary(result, combat_stats(result.combats, totals))
          scale = Runner.progress_scale(result.course_floors)

          final = %{
            summary: summary,
            analytics: encode_episode(result.analytics),
            progress:
              Runner.progress_units(result.floors, Enum.count(result.boss_clears, &elem(&1, 1))),
            progress_values: for(units <- 0..scale, do: JSON.encode!(units / scale)),
            pending: result.pending_combat && encode_episode(%{selected: result.pending_combat})
          }

          reply =
            if observer,
              do: Map.put(final, :trace, Trace.campaign_trace(seed, result, summary)),
              else: final

          {result, reply}
      end

    Map.merge(reply, %{
      strategic:
        Enum.map(records.strategic, fn row ->
          [
            encode_episode([row.frame, row.selected, row.behavior]),
            row.selected,
            Runner.progress_units(row.floors, row.boss_clears)
          ]
        end),
      tactical: encode_episode(tactical_records(records.combats)),
      dictionary: encode_episode(entries)
    })
  end

  defp drain_trace(state, nil), do: {[], state}

  defp drain_trace({run, campaign, left, course_floors}, Trace) do
    {floors, capture} = Trace.drain_campaign(campaign.capture)
    {floors, {run, %{campaign | capture: capture}, left, course_floors}}
  end

  defp run(seed, checkpoint, dictionary, strategic, tactical, options, observer) do
    mode = if Keyword.get(options, :evaluation, false), do: :greedy, else: :sample

    search =
      options
      |> Keyword.put(:potion_pool, Potions.shuffled_deck(0))
      |> Keyword.put_new(:depth, 32)

    strategy = {mode, strategic}

    settings = [
      combat_limit: @combat_limit,
      sample_combat: mode == :sample,
      observer: observer,
      strategic_frame: &prepare/1,
      strategic_record: &encode_frame/1,
      tactical_frame: &encode_tactical/1,
      slice: options[:slice]
    ]

    Experience.with_dictionary(dictionary, fn ->
      case checkpoint do
        nil ->
          {run, rng} = campaign_case(seed, options)
          Runner.play(run, rng, strategy, tactical, search, @limit, settings)

        checkpoint ->
          Runner.resume(checkpoint, strategy, tactical, search, settings)
      end
    end)
  end

  def replay(seed, strategic, combats, options) do
    {run, _rng} = campaign_case(seed, options)

    Runner.replay_actions(
      run,
      strategic,
      combats,
      @limit,
      Keyword.put(options, :combat_limit, @combat_limit)
    )
  end

  defp campaign_case(seed, options),
    do:
      Rollout.campaign_case(
        seed,
        Keyword.get(options, :ascension, 0),
        Keyword.get(options, :character, "all")
      )

  def prepare(%{observation: observation, actions: actions, previews: previews}),
    do: RunFeatures.prepare_run_frame(observation, actions, previews)

  # Serialize each frame while its owning decision is live. Retaining the
  # nested Elixir lists across an entire campaign grows the WASM process heap.
  defp encode_tactical(frame), do: frame |> Tactical.prepare() |> encode_frame()

  defp encode_frame(prepared),
    do: {:json_frame, prepared |> Experience.encode_shared_frame() |> JSON.encode!()}

  def encode_episode(episode), do: JSON.encode!(episode, &encode_json/2)
  defp encode_json({:json_frame, raw}, _encoder), do: raw

  defp encode_json(value, encoder) when is_map(value) and not is_struct(value) do
    value
    |> Enum.sort_by(fn {key, _} -> to_string(key) end)
    |> :json.encode_key_value_list(encoder)
  end

  defp encode_json(value, encoder), do: JSON.protocol_encode(value, encoder)

  def summary(result), do: summary(result, combat_stats(result.combats, @empty_combat_stats))

  defp summary(result, combat_stats) do
    run = result.final_run
    act = Map.fetch!(@acts, run.region)

    hp =
      case run.combat do
        nil -> State.actor!(run.items.state, run.items.owner).hp
        combat -> State.actor!(combat.state, combat.player).hp
      end

    Map.merge(combat_stats, %{
      count: 1,
      wins: flag(result.won),
      losses: flag(result.status == :lost),
      truncated: flag(result.status not in [:won, :lost]),
      hp: hp,
      decisions: result.steps,
      total_floors: result.floors,
      act_ii: flag(act >= 2),
      act_iii: flag(act >= 3),
      card_claims: Map.get(result.decision_mix, :card_claims, 0),
      card_skips: Map.get(result.decision_mix, :card_skips, 0)
    })
  end

  defp episode(seed, result, dictionary) do
    strategic =
      result.capped_strategic ||
        Enum.map(result.strategic, fn row ->
          [row.frame, row.selected, row.behavior, row.step_progress, row.step_win, row.done]
        end)

    tactical = tactical_records(result.combats)

    tactical =
      if result.pending_combat,
        do: tactical ++ [%{selected: result.pending_combat}],
        else: tactical

    [seed, summary(result), strategic, tactical, dictionary, result.analytics]
  end

  defp tactical_records(combats) do
    Enum.map(combats, fn combat ->
      %{
        hp: combat.outcome.hp,
        deck_size: combat.deck_size,
        value: [flag(combat.outcome.won), combat.outcome.hp_fraction],
        frames: Enum.map(combat.decisions, &[&1.frame, &1.policy, &1.selected])
      }
    end)
  end

  defp combat_stats(combats, stats) do
    Enum.reduce(combats, stats, fn combat, stats ->
      %{
        combats: stats.combats + 1,
        combat_wins: stats.combat_wins + flag(combat.outcome.won),
        combat_hp: stats.combat_hp + combat.outcome.hp,
        combat_deck_size: stats.combat_deck_size + combat.deck_size
      }
    end)
  end

  defp flag(true), do: 1
  defp flag(false), do: 0
end
