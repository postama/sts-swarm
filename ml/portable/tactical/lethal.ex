defmodule SpireML.Tactical.Lethal do
  @moduledoc "Bounded proof of a same-turn win through public consequence previews."
  alias Spire.{Consequence, ModelObservation}
  alias SpireML.Tactical.{Baseline, Position}

  def find(%{phase: :play} = combat, frame) do
    {action, _remaining} = find(combat, Enum.zip(frame.actions, frame.previews), 4, 32)
    action
  end

  def find(_combat, _frame), do: nil

  defp find(combat, choices, depth, remaining) do
    case Enum.find(choices, fn {action, preview} ->
           action != :end_turn and preview.outcome == :won
         end) do
      {action, _} -> {action, remaining}
      nil when depth == 1 or remaining == 0 -> {nil, remaining}
      nil -> search_choices(combat, choices, depth, remaining)
    end
  end

  defp search_choices(combat, choices, depth, remaining) do
    choices
    |> Enum.filter(fn {action, preview} ->
      action != :end_turn and preview.status in [:resolved, :requires_choice]
    end)
    |> Enum.sort_by(
      fn {action, preview} ->
        Baseline.lethal_score(action, preview, combat.player)
      end,
      :desc
    )
    |> Enum.reduce_while({nil, remaining}, fn {action, _}, {nil, left} ->
      next = Position.step(combat, action)
      actions = ModelObservation.combat_action_pairs(next)
      cost = length(actions)

      if next.turn == combat.turn and cost > 0 and cost <= left do
        choices =
          for {reference, action} <- actions, reference != :end_turn do
            {reference, Consequence.preview(next, action)}
          end

        case find(next, choices, depth - 1, left - cost) do
          {nil, 0} -> {:halt, {nil, 0}}
          {nil, left} -> {:cont, {nil, left}}
          {_action, left} -> {:halt, {action, left}}
        end
      else
        {:cont, {nil, left}}
      end
    end)
  end
end
