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
end
