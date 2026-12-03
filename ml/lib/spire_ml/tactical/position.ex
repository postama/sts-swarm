defmodule SpireML.Tactical.Position do
  @moduledoc "Public decision frames and combat outcome labels."
  alias Spire.{Combat, Consequence, ModelObservation, State}

  def terminal?(combat), do: combat.phase in [:won, :lost]

  def outcome(combat) do
    player = State.actor!(combat.state, combat.player)

    %{
      won: combat.phase == :won,
      hp: player.hp,
      hp_fraction: player.hp / player.max_hp
    }
  end

  def observe(combat) do
    observation = ModelObservation.observe(combat)
    %{observation: observation, actions: Enum.sort(observation.legal_actions.items)}
  end

  def frame(combat), do: frame(combat, observe(combat))

  def frame(combat, frame) do
    previews =
      Enum.map(frame.actions, fn reference ->
        Consequence.preview(combat, ModelObservation.engine_action(combat, reference))
      end)

    Map.put(frame, :previews, previews)
  end

  def step(combat, reference) do
    action = ModelObservation.engine_action(combat, reference)
    combat |> Combat.step(action) |> elem(0)
  end

  @doc """
  HP lost by passing and discarding in public reference order.

  Returns nil if hidden chance or another choice intervenes before the enemy
  turn finishes. The result describes only this specific discard sequence.
  """
  def pass_loss(combat) do
    if :end_turn in Combat.legal_actions(combat) do
      current_hp = State.actor!(combat.state, combat.player).hp

      case pass_hp(combat, :end_turn) do
        nil -> nil
        hp -> current_hp - hp
      end
    end
  end

  defp pass_hp(combat, action) do
    %{observation: view, trace: trace} = result = Combat.preview(combat, action)

    case Enum.find(trace, &(&1.op == :turn_reset and &1.player == combat.player)) do
      %{before: %{hp: hp}} -> hp
      nil -> continue_pass(combat, action, view, result[:status])
    end
  end

  defp continue_pass(_combat, _action, %{phase: phase} = view, _status)
       when phase in [:won, :lost],
       do: view.state.actors[view.player].hp

  defp continue_pass(combat, action, %{phase: :discard, legal_actions: actions}, nil) do
    case Enum.sort(actions) do
      [{:discard, _} = discard | _] ->
        {next, _trace} = Combat.step(combat, action)
        pass_hp(next, discard)

      _ ->
        nil
    end
  end

  defp continue_pass(_combat, _action, _view, _status), do: nil
end
