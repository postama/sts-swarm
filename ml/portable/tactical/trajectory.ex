defmodule SpireML.Tactical.Trajectory do
  @moduledoc "Seeded solo self-play with public visit targets and terminal combat outcomes."
  alias Spire.RNG
  alias SpireML.Tactical.{Position, Search}

  def collect(%{combat: combat, deck: deck, rng: rng}, guide, search, limit) do
    collect(combat, deck, rng, guide, search, limit, [])
  end

  defp collect(combat, deck, rng, guide, search, left, decisions) do
    cond do
      Position.terminal?(combat) ->
        outcome = Position.outcome(combat)
        value = [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]
        {:ok, Enum.map(Enum.reverse(decisions), &Map.put(&1, :value, value)), outcome}

      left == 0 or Position.observe(combat).actions == [] ->
        {:truncated, length(decisions)}

      true ->
        frame = Position.frame(combat)

        {action, policy, rng} =
          case frame.actions do
            [action] ->
              {action, [1.0], rng}

            actions ->
              {result, rng} = Search.run(combat, deck, rng, guide, search)

              if combat.turn >= Keyword.get(search, :greedy_after_turn, :infinity) do
                {result.action, result.policy, rng}
              else
                {draw, rng} = RNG.random(rng)
                {sample(actions, result.policy, draw), result.policy, rng}
              end
          end

        decision = %{frame: frame, policy: policy}

        collect(Position.step(combat, action), deck, rng, guide, search, left - 1, [
          decision | decisions
        ])
    end
  end

  defp sample([last], [_], _draw), do: last
  defp sample([action | _], [probability | _], draw) when draw < probability, do: action

  defp sample([_ | actions], [probability | rest], draw),
    do: sample(actions, rest, draw - probability)
end
