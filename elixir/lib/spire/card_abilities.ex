defmodule Spire.CardAbilities do
  @moduledoc "Installs copy-bound intrinsic abilities using the shared reaction interpreter."
  alias Spire.{CardMove, CardRef, Catalog, Condition, State, Target, Trigger}

  @doc "Refresh after acquisition, removal or upgrade. Pending snapshots keep their original body."
  def sync(%State{} = state, %Catalog{} = catalog, owner) do
    zones = State.zones!(state, owner)

    expected =
      CardMove.zones()
      |> Enum.reject(&(&1 == :supply))
      |> Enum.flat_map(&Map.fetch!(zones, &1))
      |> Enum.flat_map(fn copy ->
        card = Catalog.card!(catalog, state, copy)

        abilities(card)
        |> Enum.with_index()
        |> Enum.map(fn {trigger, index} ->
          {id(owner, copy, index),
           Trigger.bind_targets(trigger, %{self: owner, source_card: copy})}
        end)
      end)
      |> Map.new()

    triggers =
      state.reactions.triggers
      |> Enum.reject(fn {id, _trigger} -> String.starts_with?(id, prefix(owner)) end)
      |> Map.new()
      |> Map.merge(expected)

    %{state | reactions: %{state.reactions | triggers: triggers}}
  end

  @doc "Removes abilities of a copy that returned to supply; queued reactions keep their bodies."
  def retire(%State{} = state, owner, copy) do
    prefix = copy_prefix(owner, copy)

    triggers =
      Map.reject(state.reactions.triggers, fn {id, _trigger} ->
        String.starts_with?(id, prefix)
      end)

    %{state | reactions: %{state.reactions | triggers: triggers}}
  end

  defp abilities(card) do
    owner = Target.relative(:self)
    copy = CardRef.relative(:source)

    ethereal =
      if card.ethereal do
        [
          Trigger.new(:card_turn_end, CardMove.new(owner, copy, :hand, :exhaust, :ethereal),
            actor: owner,
            card: copy,
            condition: Condition.negate(Condition.card_retention_granted(owner, copy)),
            resolution_condition: Condition.negate(Condition.card_retention_granted(owner, copy))
          )
        ]
      else
        []
      end

    Enum.map(card.intrinsic ++ ethereal, fn trigger ->
      if trigger.event == :card_turn_end,
        do: %{
          trigger
          | resolution_condition:
              Condition.all([
                Condition.card_in(owner, copy, :hand),
                trigger.resolution_condition
              ])
        },
        else: trigger
    end)
  end

  defp prefix(owner), do: "@intrinsic/" <> Base.url_encode64(owner, padding: false) <> "/"

  defp copy_prefix(owner, copy),
    do: prefix(owner) <> Base.url_encode64(copy, padding: false) <> "/"

  defp id(owner, copy, index), do: copy_prefix(owner, copy) <> Integer.to_string(index)
end
