defmodule SpireML.Tactical.Trajectory do
  @moduledoc "Seeded solo self-play with public visit targets and terminal combat outcomes."
  alias Spire.RNG
  alias SpireML.Tactical.{Position, Search}

  def collect(game, guide, search, limit) do
    {result, _, _} = collect_with_steps(game, guide, search, limit, nil, &step/3)
    result
  end

  @doc "Collects the standard trajectory with a caller-supplied accumulator on actual transitions."
  def collect_with_steps(game, guide, search, limit, captured, advance) do
    %{combat: combat, deck: deck, rng: rng} = game

    collect(
      combat,
      deck,
      rng,
      guide,
      Keyword.put(search, :root_noise, not Keyword.get(search, :evaluation, false)),
      limit,
      [],
      captured,
      advance
    )
  end

  def replay_actions(combat, selected, limit, captured, advance) when is_list(selected) do
    {:ok, replay(combat, selected, limit, captured, advance)}
  catch
    {:recorded_actions, reason} -> {:error, reason}
  end

  def replay_actions(_combat, _selected, _limit, _captured, _advance),
    do: {:error, "Expected a Tactical action list."}

  defp replay(combat, selected, left, captured, advance) do
    actions =
      if left > 0 and not Position.terminal?(combat),
        do: Position.action_references(combat),
        else: []

    case actions do
      [] when selected == [] ->
        {combat, left, captured}

      [] ->
        throw({:recorded_actions, "Unused recorded actions at the end of combat."})

      actions ->
        {action, rest} = Position.take_recorded_action!(actions, selected)
        {captured, next} = advance.(captured, combat, action)
        replay(next, rest, left - 1, captured, advance)
    end
  end

  defp step(captured, combat, action), do: {captured, Position.step(combat, action)}

  defp collect(combat, deck, rng, guide, search, left, decisions, captured, advance) do
    cond do
      Position.terminal?(combat) ->
        outcome = Position.outcome(combat)
        value = [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]
        labeled = Enum.map(Enum.reverse(decisions), &Map.put(&1, :value, value))
        {{:ok, labeled, outcome}, combat, captured}

      left == 0 or Position.observe(combat).actions == [] ->
        selected = Enum.reverse(decisions) |> Enum.map(& &1.selected)
        {{:truncated, selected, Position.outcome(combat)}, combat, captured}

      true ->
        frame = Position.frame(combat)

        {action, policy, rng} =
          case frame.actions do
            [action] ->
              {action, [1.0], rng}

            actions ->
              {result, rng} =
                Search.run(combat, deck, rng, guide, Keyword.put(search, :root_frame, frame))

              if Keyword.get(search, :evaluation, false) do
                {result.action, result.policy, rng}
              else
                {draw, rng} = RNG.random(rng)
                {sample(actions, result.policy, draw), result.policy, rng}
              end
          end

        selected = Enum.find_index(frame.actions, &(&1 == action))
        decision = %{frame: frame, policy: policy, selected: selected}
        {captured, next} = advance.(captured, combat, action)

        collect(
          next,
          deck,
          rng,
          guide,
          search,
          left - 1,
          [decision | decisions],
          captured,
          advance
        )
    end
  end

  defp sample([last], [_], _draw), do: last
  defp sample([action | _], [probability | _], draw) when draw < probability, do: action

  defp sample([_ | actions], [probability | rest], draw),
    do: sample(actions, rest, draw - probability)
end
