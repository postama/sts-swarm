defmodule SpireML.Tactical.Baseline do
  @moduledoc "Seeded uniform legal play and a one-step public preview heuristic."
  alias Spire.RNG
  alias SpireML.Tactical.Position

  def random(combat, rng) do
    actions = Position.observe(combat).actions
    {value, rng} = RNG.random(rng)
    {Enum.at(actions, trunc(value * length(actions))), rng}
  end

  def greedy(combat, rng) do
    %{actions: actions, previews: previews, observation: observation} = Position.frame(combat)
    player = observation.player

    incoming =
      Enum.zip(actions, previews)
      |> Enum.find_value(0, fn
        {:end_turn, %{end_turn: %{net_hp_loss_if_end_turn: loss}}} -> loss
        _ -> nil
      end)

    {action, _preview} =
      Enum.zip(actions, previews)
      |> Enum.max_by(fn {action, preview} -> score(action, preview, player, incoming) end)

    {action, rng}
  end

  defp score(_action, %{outcome: :won}, _player, _incoming), do: 1.0e6
  defp score(_action, %{outcome: :lost}, _player, _incoming), do: -1.0e6
  defp score(:end_turn, _preview, _player, _incoming), do: 0.0

  defp score(_action, preview, player, incoming) do
    own = preview.actors[player].delta

    offense =
      Enum.sum(
        for {id, %{delta: delta, alive: alive}} <- preview.actors, id != player, delta do
          -delta.hp - 0.35 * delta.block + 0.4 * delta.vulnerable + if(alive, do: 0, else: 2)
        end
      )

    offense + 1.5 * own.hp + 1.25 * min(own.block, max(incoming, 0)) +
      0.4 * own.strength + 0.2 * own.energy + 0.15 * preview.known_cards_drawn_count
  end
end
