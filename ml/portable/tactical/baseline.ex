defmodule SpireML.Tactical.Baseline do
  @moduledoc "Seeded uniform legal play and a one-step public preview heuristic."
  alias Spire.RNG
  alias SpireML.Tactical.Position

  def random(combat, rng) do
    actions = Position.observe(combat).actions
    {value, rng} = RNG.random(rng)
    {Enum.at(actions, trunc(value * length(actions))), rng}
  end

  def greedy(combat, rng), do: {greedy_action(Position.frame(combat)), rng}

  def greedy_action(%{actions: actions, previews: previews} = frame) do
    incoming =
      Enum.zip(actions, previews)
      |> Enum.find_value(0, fn
        {:end_turn, %{end_turn: %{net_hp_loss_if_end_turn: loss}}} -> loss
        _ -> nil
      end)

    {action, _score} =
      Enum.zip(actions, scores(frame, incoming, 1.25)) |> Enum.max_by(&elem(&1, 1))

    action
  end

  def scores(frame, incoming, block_weight) do
    Enum.zip_with(frame.actions, frame.previews, fn action, preview ->
      score(action, preview, frame.observation.player, incoming, block_weight)
    end)
  end

  @doc false
  def lethal_score(action, preview, player), do: score(action, preview, player, 0, 0)

  defp score(_action, %{outcome: :won}, _player, _incoming, _block_weight), do: 1.0e6
  defp score(_action, %{outcome: :lost}, _player, _incoming, _block_weight), do: -1.0e6
  defp score(:end_turn, _preview, _player, _incoming, _block_weight), do: 0.0

  defp score(_action, preview, player, incoming, block_weight) do
    own = preview.actors[player].delta

    offense =
      Enum.sum(
        for {id, %{delta: delta, alive: alive}} <- preview.actors, id != player, delta do
          -delta.hp - 0.35 * delta.block + 0.4 * delta.vulnerable + if(alive, do: 0, else: 2)
        end
      )

    offense + 1.5 * own.hp + block_weight * min(own.block, max(incoming, 0)) +
      0.4 * own.strength + 0.2 * own.energy + 0.15 * preview.known_cards_drawn_count
  end
end
