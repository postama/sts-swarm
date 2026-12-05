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
    Timing.measure({:rules_ms, :observe_ms}, fn ->
      observation = ModelObservation.observe(combat)
      %{observation: observation, actions: Enum.sort(observation.legal_actions.items)}
    end)
  end

  @doc "Returns sorted public action references without constructing the model observation."
  def action_references(combat) do
    combat
    |> ModelObservation.combat_action_pairs()
    |> Enum.map(&elem(&1, 0))
    |> Enum.uniq()
  end

  def take_recorded_action!(actions, [selected | rest])
      when is_integer(selected) and selected >= 0 do
    case Enum.fetch(actions, selected) do
      {:ok, action} -> {action, rest}
      :error -> throw({:recorded_actions, "Recorded action index is outside the legal actions."})
    end
  end

  def take_recorded_action!(_actions, _selected),
    do: throw({:recorded_actions, "Missing or invalid recorded action index."})

  def frame(combat), do: frame(combat, observe(combat))

  def frame(combat, frame) do
    incoming = pass_loss(combat)

    previews =
      Enum.map(frame.actions, fn reference ->
        {action, preview, transition} =
          Timing.measure({:rules_ms, :consequence_preview_ms}, fn ->
            action = ModelObservation.engine_action(combat, reference)
            {preview, transition} = Consequence.preview_with_transition(combat, action)
            {action, preview, transition}
          end)

        case {action, preview} do
          # The normal discard sequence is a choice boundary in the single-action preview.
          {:end_turn, _} ->
            put_enemy_turn(preview, incoming, incoming)

          {_, %{status: :resolved, outcome: :won}} ->
            put_enemy_turn(preview, incoming, 0)

          {_, %{status: :resolved}} ->
            after_loss = if is_number(incoming), do: pass_loss(transition.combat)
            put_enemy_turn(preview, incoming, after_loss)

          {_, %{status: :requires_choice}} when is_number(incoming) ->
            after_loss =
              Timing.measure({:rules_ms, :pass_loss_ms}, fn ->
                public_choice_loss(transition, combat.turn, @public_choice_depth)
              end)

            put_enemy_turn(preview, incoming, after_loss)

          _ ->
            preview
        end
      end)

    Map.put(frame, :previews, previews)
  end

  defp public_choice_loss(%{status: :requires_choice, combat: next}, _turn, depth)
       when depth > 0 do
    actions = Combat.legal_actions(next)

    if actions != [] and length(actions) <= @public_choice_width do
      # An unknown branch could change the minimum.
      Enum.reduce_while(actions, nil, fn choice, best ->
        case public_choice_loss(Combat.preview_transition(next, choice), next.turn, depth - 1) do
          nil -> {:halt, nil}
          loss -> {:cont, min(best || loss, loss)}
        end
      end)
    end
  end

  defp public_choice_loss(%{combat: %{phase: :won}} = result, _turn, _depth)
       when not is_map_key(result, :status),
       do: 0

  defp public_choice_loss(%{combat: %{phase: :play, turn: turn} = next} = result, turn, depth)
       when depth < @public_choice_depth and not is_map_key(result, :status),
       do: pass_loss(next)

  defp public_choice_loss(_result, _turn, _depth), do: nil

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
    Timing.measure({:rules_ms, :step_ms}, fn ->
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
    Timing.measure({:rules_ms, :pass_loss_ms}, fn ->
      with %{combat: _} = result <- Combat.preview_transition_if_legal(combat, :end_turn),
           hp when is_number(hp) <- pass_hp(result) do
        State.actor!(combat.state, combat.player).hp - hp
      end
    end)
  end

  defp pass_hp(%{combat: next, trace: trace} = result) do
    case Enum.find(trace, &(&1.op == :turn_reset and &1.player == next.player)) do
      %{before: %{hp: hp}} -> hp
      nil -> continue_pass(next, result[:status])
    end
  end

  defp continue_pass(%{phase: phase} = next, _status) when phase in [:won, :lost],
    do: State.actor!(next.state, next.player).hp

  defp continue_pass(%{phase: :discard} = next, nil) do
    case Enum.sort(Combat.legal_actions(next)) do
      [{:discard, _} = discard | _] ->
        next |> Combat.preview_transition(discard) |> pass_hp()

      _ ->
        nil
    end
  end

  defp continue_pass(_next, _status), do: nil
end
