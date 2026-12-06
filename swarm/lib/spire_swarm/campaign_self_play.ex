defmodule SpireSwarm.CampaignSelfPlay do
  @moduledoc "Deterministic Acts I–III self-play with callback-driven policy/value inference."

  alias Spire.State
  alias Spire.Content.BoardGame.Potions
  alias SpireML.Strategic.Runner
  alias SpireSwarm.{Experience, Rollout, Tactical}
  alias SpireTactical.RunFeatures

  @limit 2_000
  @combat_limit 150
  @acts %{exordium: 1, city: 2, beyond: 3}

  def play(seed, strategic, tactical, options, observer \\ nil),
    do: segment(seed, nil, strategic, tactical, options, observer)

  def segment(seed, checkpoint, strategic, tactical, options, observer) do
    mode = if Keyword.get(options, :evaluation, false), do: :greedy, else: :sample

    search =
      options
      |> Keyword.put(:potion_pool, Potions.shuffled_deck(0))
      |> Keyword.put(:depth, 12)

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

    {checkpoint, dictionary} = checkpoint || {nil, nil}

    {result, dictionary} =
      Experience.with_dictionary(dictionary, fn ->
        case checkpoint do
          nil ->
            {run, rng} = campaign_case(seed, options)
            Runner.play(run, rng, strategy, tactical, search, @limit, settings)

          checkpoint ->
            Runner.resume(checkpoint, strategy, tactical, search, settings)
        end
      end)

    case result do
      {:continue, state} -> {:continue, {state, dictionary}}
      %{} -> {result, episode(seed, result, Experience.dictionary_entries(dictionary))}
    end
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

  def summary(result) do
    run = result.final_run
    act = Map.fetch!(@acts, run.region)

    hp =
      case run.combat do
        nil -> State.actor!(run.items.state, run.items.owner).hp
        combat -> State.actor!(combat.state, combat.player).hp
      end

    combats = result.combats

    %{
      count: 1,
      wins: flag(result.won),
      losses: flag(result.status == :lost),
      truncated: flag(result.status not in [:won, :lost]),
      hp: hp,
      decisions: result.steps,
      total_floors: result.floors,
      act_ii: flag(act >= 2),
      act_iii: flag(act >= 3),
      combats: length(combats),
      combat_wins: Enum.count(combats, & &1.outcome.won),
      combat_hp: Enum.sum(Enum.map(combats, & &1.outcome.hp)),
      combat_deck_size: Enum.sum(Enum.map(combats, & &1.deck_size)),
      card_claims: Map.get(result.decision_mix, :card_claims, 0),
      card_skips: Map.get(result.decision_mix, :card_skips, 0)
    }
  end

  defp episode(seed, result, dictionary) do
    strategic =
      result.capped_strategic ||
        Enum.map(result.strategic, fn row ->
          [row.frame, row.selected, row.behavior, row.step_progress, row.step_win, row.done]
        end)

    tactical =
      Enum.map(result.combats, fn combat ->
        %{
          hp: combat.outcome.hp,
          deck_size: combat.deck_size,
          value: [flag(combat.outcome.won), combat.outcome.hp_fraction],
          frames: Enum.map(combat.decisions, &[&1.frame, &1.policy, &1.selected])
        }
      end)

    tactical =
      if result.pending_combat,
        do: tactical ++ [%{selected: result.pending_combat}],
        else: tactical

    [seed, summary(result), strategic, tactical, dictionary, result.analytics]
  end

  defp flag(true), do: 1
  defp flag(false), do: 0
end
