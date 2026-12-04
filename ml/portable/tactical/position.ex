defmodule SpireML.Tactical.Position do
  @moduledoc "Public decision frames and combat outcome labels."
  alias Spire.{Combat, Consequence, ModelObservation, State}
  alias SpireTactical.Timing

  @public_choice_depth 2
  @public_choice_width 8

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
    Timing.measure(:rules_ms, fn ->
      observation = ModelObservation.observe(combat)
      %{observation: observation, actions: Enum.sort(observation.legal_actions.items)}
    end)
  end

  def frame(combat), do: frame(combat, observe(combat))

  def frame(combat, frame) do
    Timing.measure(:rules_ms, fn -> with_previews(combat, frame) end)
  end

  defp with_previews(combat, frame) do
    incoming = pass_loss(combat)

    previews =
      Enum.map(frame.actions, fn reference ->
        action = ModelObservation.engine_action(combat, reference)
        preview = Consequence.preview(combat, action)

        case {action, preview} do
          # The normal discard sequence is a choice boundary in the single-action preview.
          {:end_turn, _} ->
            put_enemy_turn(preview, incoming, incoming)

          {_, %{status: :resolved, outcome: :won}} ->
            put_enemy_turn(preview, incoming, 0)

          {_, %{status: :resolved}} ->
            after_loss = if is_number(incoming), do: pass_loss(step(combat, reference))
            put_enemy_turn(preview, incoming, after_loss)

          {_, %{status: :requires_choice}} when is_number(incoming) ->
            after_loss = public_choice_loss(combat, action, @public_choice_depth)
            put_enemy_turn(preview, incoming, after_loss)

          _ ->
            preview
        end
      end)

    Map.put(frame, :previews, previews)
  end

  defp public_choice_loss(combat, action, depth) do
    case Combat.preview(combat, action) do
      %{status: :requires_choice, observation: %{legal_actions: [_ | _] = actions}}
      when depth > 0 and length(actions) <= @public_choice_width ->
        {next, _trace} = Combat.step(combat, action)

        # An unknown branch could change the minimum.
        Enum.reduce_while(actions, nil, fn choice, best ->
          case public_choice_loss(next, choice, depth - 1) do
            nil -> {:halt, nil}
            loss -> {:cont, min(best || loss, loss)}
          end
        end)

      %{observation: %{phase: :won}} = result when not is_map_key(result, :status) ->
        0

      %{observation: %{phase: :play, turn: turn}} = result
      when depth < @public_choice_depth and turn == combat.turn and
             not is_map_key(result, :status) ->
        {next, _trace} = Combat.step(combat, action)
        pass_loss(next)

      _ ->
        nil
    end
  end

  defp put_enemy_turn(preview, incoming, after_loss) do
    prevented =
      if is_number(incoming) and is_number(after_loss), do: max(0, incoming - after_loss)

    Map.put(preview, :enemy_turn, %{
      incoming_hp_loss: incoming,
      after_hp_loss: after_loss,
      prevented_hp_loss: prevented
    })
  end

  def step(combat, reference) do
    Timing.measure(:rules_ms, fn ->
      action = ModelObservation.engine_action(combat, reference)
      combat |> Combat.step(action) |> elem(0)
    end)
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
