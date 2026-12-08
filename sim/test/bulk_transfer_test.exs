defmodule Spire.BulkTransferTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    Codec,
    Condition,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  defp initial(hand \\ ["a", "b"]) do
    State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
    |> State.put_zones("p", Zones.new(hand: hand, retained: hand, discard: ["old"]))
  end

  test "automatic hand discards share one completed occurrence state and one action" do
    empty =
      Condition.compare(:eq, Quantity.resource("p", :hand_count), Quantity.literal(:count, 0))

    state =
      initial()
      |> Reactions.register(
        "each",
        Trigger.new(
          :manual_card_discarded,
          Effect.gain_energy("p", Quantity.literal(:energy, 1)),
          condition: empty
        )
      )
      |> Reactions.register(
        "action",
        Trigger.new(
          :discard_action,
          Effect.gain_block("p", Quantity.literal(:block, 1))
        )
      )

    rule =
      Program.transfer_all(Target.relative(:self), :hand, :discard, :manual_discard)
      |> Program.bind_targets(%{self: "p"})
      |> Program.bind(Quantity.literal(:count, 99))
      |> Program.bind_context(%{})

    {queued, trace} = Program.run(state, Codec.decode_rule(Codec.encode_rule(rule)))
    assert State.zones!(queued, "p").discard == ["old", "a", "b"]
    assert State.zones!(queued, "p").retained == []
    assert TurnStats.get(queued, "p").manual_discards == 2
    assert TurnStats.get(queued, "p").discard_actions == 1
    assert length(Reactions.available(queued)) == 3
    assert Program.preview(state, rule) == %{observation: State.observe(queued), trace: trace}

    done =
      Enum.reduce(Reactions.available(queued), queued, fn id, state ->
        {state, _} = Reactions.resolve(state, id)
        state
      end)

    assert {State.actor!(done, "p").energy, State.actor!(done, "p").block} == {2, 1}
  end

  test "empty and end-turn transfers emit no manual discard action; exhaust keeps per-card facts" do
    for {hand, to, reason, exhausted} <- [
          {[], :discard, :manual_discard, 0},
          {["a", "b"], :discard, :end_turn, 0},
          {["a", "b"], :exhaust, :effect, 2}
        ] do
      state =
        initial(hand)
        |> Reactions.register(
          "manual",
          Trigger.new(:discard_action, Effect.gain_block("p", Quantity.literal(:block, 1)))
        )
        |> Reactions.register(
          "exhaust",
          Trigger.new(:card_exhausted, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
        )

      {next, trace} = Program.run(state, Program.transfer_all("p", :hand, to, reason))
      assert length(trace) == length(hand)
      assert TurnStats.get(next, "p").discard_actions == 0
      assert TurnStats.get(next, "p").cards_exhausted == exhausted
      assert length(Reactions.available(next)) == exhausted
      assert State.zones!(next, "p").retained == []
    end
  end

  test "bulk programs obey terminal combat boundaries and reject hidden or mixed transfers" do
    state = initial()
    terminal = %{state | actors: Map.update!(state.actors, "e", &%{&1 | hp: 0})}

    {next, []} =
      Program.run(terminal, Program.transfer_all("p", :hand, :discard, :manual_discard),
        combat: true
      )

    assert next == terminal
    assert_raise ArgumentError, fn -> apply(Program, :transfer_all, ["p", :draw, :discard]) end
    assert_raise ArgumentError, fn -> apply(Program, :transfer_all, ["p", :hand, :hand]) end

    assert_raise ArgumentError, fn ->
      CardMove.resolve_batch(initial(), [
        CardMove.new("p", "a", :hand, :discard, :manual_discard),
        CardMove.new("p", "b", :hand, :exhaust)
      ])
    end

    move = CardMove.new("p", "a", :hand, :discard, :manual_discard)
    assert_raise ArgumentError, fn -> CardMove.resolve_batch(initial(), [move, move]) end
  end
end
