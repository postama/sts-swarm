defmodule SpireML.Rollout do
  @moduledoc "Trusted simulator execution. Only public frames and separately derived labels enter the dataset."
  alias Spire.{Action, Catalog, Combat, ModelObservation, RNG, Run}
  alias SpireML.Scenario

  def samples(recipe, seed, decisions) do
    prepared = if is_map_key(recipe, :recipe), do: recipe, else: Scenario.prepare(recipe)
    {combat, rng} = Scenario.build(prepared, seed)
    [_enemy] = combat.enemy_order
    probe = prepared.recipe["probe_card"]
    collect(combat, rng, decisions, probe, [], %{decisions: 0, chance: 0, unsupported: 0})
  end

  def finish(recipe, seed, limit) do
    {game, rng} = Scenario.build(recipe, seed)
    finish_game(game, rng, limit, 0)
  end

  defp collect(_combat, _rng, 0, _probe, rows, counts), do: {Enum.reverse(rows), counts}

  defp collect(combat, rng, left, probe, rows, counts) do
    before = ModelObservation.observe(combat)

    plays =
      Enum.filter(before.legal_actions.items, fn
        {:play, %Action{copy: copy}} ->
          is_nil(probe) or Catalog.card!(combat.catalog, combat.state, copy).key == probe

        _ ->
          false
      end)

    case choose(plays, rng) do
      nil ->
        {Enum.reverse(rows), counts}

      {ref, rng} ->
        action = ModelObservation.engine_action(combat, ref)
        {next, _trace} = Combat.step(combat, action)
        counts = Map.update!(counts, :decisions, &(&1 + 1))

        # Preview only checks whether this selected transition crosses chance.
        # No preview values become features or labels.
        {rows, counts} =
          case Combat.preview(combat, action) do
            %{status: :requires_chance} ->
              {rows, Map.update!(counts, :chance, &(&1 + 1))}

            %{status: status} when status in [:requires_choice, :requires_run_choice] ->
              {rows, Map.update!(counts, :unsupported, &(&1 + 1))}

            _ ->
              after_frame = ModelObservation.observe(next)

              {[
                 %{observation: before, action: ref, labels: labels(before, after_frame, ref)}
                 | rows
               ], counts}
          end

        collect(next, rng, left - 1, probe, rows, counts)
    end
  end

  defp labels(before, after_frame, {:play, action}) do
    player = delta(before, after_frame, before.player)
    # Untargeted attacks can still hit the designated enemy in solo scenarios.
    target = action.target || hd(before.enemy_order.items)
    enemy = delta(before, after_frame, target)
    [player.hp, player.block, enemy.hp, enemy.block, enemy.defeated]
  end

  defp delta(before, after_frame, id) do
    initial = Map.fetch!(before.state.actors, id)
    final = Map.get(after_frame.state.actors, id, %{hp: 0, block: 0})

    %{
      hp: final.hp - initial.hp,
      block: final.block - initial.block,
      defeated: if(initial.hp > 0 and final.hp == 0, do: 1, else: 0)
    }
  end

  defp finish_game(%{phase: phase}, _, _, steps) when phase in [:won, :lost],
    do: {phase, steps}

  defp finish_game(_game, _, 0, steps), do: {:truncated, steps}

  defp finish_game(game, rng, left, steps) do
    case choose(legal_actions(game), rng) do
      nil -> {:stalled, steps}
      {action, rng} -> finish_game(step(game, action), rng, left - 1, steps + 1)
    end
  end

  defp legal_actions(%Combat{} = game) do
    actions = Combat.legal_actions(game)
    plays = Enum.filter(actions, &match?({:play, _}, &1))
    if plays == [], do: actions, else: plays
  end

  defp legal_actions(%Run{} = game), do: Run.legal_actions(game)
  defp step(%Combat{} = game, action), do: game |> Combat.step(action) |> elem(0)
  defp step(%Run{} = game, action), do: Run.step(game, action)

  defp choose([], _rng), do: nil

  defp choose(actions, rng) do
    ordered = Enum.sort(actions)
    {value, rng} = RNG.random(rng)
    {Enum.at(ordered, trunc(value * length(ordered))), rng}
  end
end
