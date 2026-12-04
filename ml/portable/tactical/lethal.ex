defmodule SpireML.Tactical.Lethal do
  @moduledoc "Bounded proof of a same-turn win through public consequence previews."
  alias SpireML.Tactical.{Baseline, Position}

  def find(%{phase: :play} = combat, frame) do
    {action, _remaining} = find(combat, frame, 4, 32)
    action
  end

  def find(_combat, _frame), do: nil

  defp find(combat, frame, depth, remaining) do
    choices = Enum.zip(frame.actions, frame.previews)

    case Enum.find(choices, fn {action, preview} ->
           action != :end_turn and preview.outcome == :won
         end) do
      {action, _} -> {action, remaining}
      nil when depth == 1 or remaining == 0 -> {nil, remaining}
      nil -> search_choices(combat, frame, choices, depth, remaining)
    end
  end

  defp search_choices(combat, frame, choices, depth, remaining) do
    choices
    |> Enum.zip(Baseline.scores(frame, 0, 0))
    |> Enum.filter(fn {{action, preview}, _} ->
      action != :end_turn and preview.status in [:resolved, :requires_choice]
    end)
    |> Enum.sort_by(fn {_, score} -> score end, :desc)
    |> Enum.reduce_while({nil, remaining}, fn {{action, _}, _}, {nil, left} ->
      next = Position.step(combat, action)
      next_frame = Position.observe(next)
      cost = max(1, length(next_frame.actions))

      if next.turn == combat.turn and cost <= left and next_frame.actions != [] do
        next_frame = Position.frame(next, next_frame)

        case find(next, next_frame, depth - 1, left - cost) do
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
