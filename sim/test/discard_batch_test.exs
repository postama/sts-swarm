defmodule Spire.DiscardBatchTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    CardRef,
    ChooseCards,
    Choices,
    Codec,
    Condition,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/discard_batch.json") |> File.read!() |> :json.decode()
  defp state(energy \\ 0),
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: energy),
        "e" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", Zones.new(hand: ["a", "b", "c"]))

  defp choice(timing \\ :simultaneous) do
    ChooseCards.new(
      "p",
      :hand,
      Quantity.literal(:count, 0),
      Quantity.literal(:count, 3),
      CardMove.new("p", CardRef.relative(:chosen), :hand, :discard, :manual_discard),
      timing: timing
    )
  end

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id)
        drain(next)
    end
  end

  test "four Python probes agree on per-card and per-action scope, including zero cards" do
    for example <- @fixtures["cases"] do
      initial =
        state()
        |> Reactions.register(
          "per-card",
          Trigger.new(
            :manual_card_discarded,
            Effect.gain_energy("p", Quantity.literal(:energy, 1))
          )
        )
        |> Reactions.register(
          "per-action",
          Trigger.new(
            :discard_action,
            Effect.gain_block("p", Quantity.literal(:block, 1))
          )
        )

      {waiting, _} = Program.run(initial, choice())
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      {queued, trace} = Choices.resolve(waiting, example["selected"])

      assert Choices.preview(waiting, example["selected"]) == %{
               observation: State.observe(queued),
               trace: trace
             }

      assert State.actor!(queued, "p").energy == 0
      assert State.actor!(queued, "p").block == 0
      assert TurnStats.get(queued, "p").manual_discards == example["per_card"]
      assert TurnStats.get(queued, "p").discard_actions == example["per_action"]

      if queued.reactions.pending != [],
        do: assert(length(Enum.uniq(Enum.map(queued.reactions.pending, & &1.batch))) == 1)

      next = drain(queued)
      assert State.actor!(next, "p").energy == example["per_card"]
      assert State.actor!(next, "p").block == example["per_action"]
      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").discard == example["discard"]
    end
  end

  test "batch predicates see all transfers completed; ordered moves retain intermediate occurrence states" do
    condition =
      Condition.compare(:eq, Quantity.resource("p", :hand_count), Quantity.literal(:count, 1))

    for {timing, count} <- [{:simultaneous, 2}, {:ordered, 1}] do
      initial =
        state()
        |> Reactions.register(
          "end-state",
          Trigger.new(
            :manual_card_discarded,
            Program.sequence([]),
            condition: condition
          )
        )

      {waiting, _} = Program.run(initial, choice(timing))
      {queued, _} = Choices.resolve(waiting, ["a", "b"])
      assert length(queued.reactions.pending) == count

      assert TurnStats.get(queued, "p").discard_actions ==
               if(timing == :simultaneous, do: 1, else: 2)
    end
  end

  test "abilities from the same batch can be selected in either order" do
    initial =
      state(1)
      |> Reactions.register(
        "a",
        Trigger.new(
          :manual_card_discarded,
          Effect.gain_energy("p", Quantity.literal(:energy, 1)),
          card: "a"
        )
      )
      |> Reactions.register(
        "b",
        Trigger.new(
          :manual_card_discarded,
          Effect.gain_energy("p", Quantity.resource("p", :energy)),
          card: "b"
        )
      )

    {waiting, _} = Program.run(initial, choice())
    {queued, _} = Choices.resolve(waiting, ["a", "b"])
    [a, b] = Reactions.available(queued)
    {first, _} = Reactions.resolve(queued, a)
    {first, _} = Reactions.resolve(first, b)
    {second, _} = Reactions.resolve(queued, b)
    {second, _} = Reactions.resolve(second, a)
    assert State.actor!(first, "p").energy == 4
    assert State.actor!(second, "p").energy == 3
  end

  test "manual single moves count one action; end-turn and cleanup movement do not" do
    for {from, reason, expected} <- [
          {:hand, :manual_discard, 1},
          {:hand, :end_turn, 0},
          {:playing, :cleanup, 0}
        ] do
      initial = state() |> State.put_zones("p", Zones.new([{from, ["a"]}]))
      {next, _} = CardMove.resolve(initial, CardMove.new("p", "a", from, :discard, reason))
      assert TurnStats.get(next, "p").discard_actions == expected
    end
  end

  test "timing is explicit in mechanics and strict worker exchange" do
    rule = choice()
    assert Program.mechanics(rule).timing == :simultaneous
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    doc = Codec.encode_rule(rule) |> :json.decode()
    bad = put_in(doc, ["payload"], Map.delete(doc["payload"], "timing"))

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    assert_raise ArgumentError, fn ->
      ChooseCards.new(
        "p",
        :hand,
        Quantity.literal(:count, 1),
        Quantity.literal(:count, 1),
        Effect.gain_energy("p", Quantity.literal(:energy, 1)),
        timing: :simultaneous
      )
    end
  end
end
