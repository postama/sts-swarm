defmodule Spire.TurnStatsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardRef,
    CardPlay,
    Catalog,
    ChooseCards,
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

  @fixtures __DIR__ |> Path.join("fixtures/turn_stats.json") |> File.read!() |> :json.decode()
  defp state(zones),
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", zones)

  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "18 actual Python sequences agree on completed plays, Attacks and manual discards" do
    for example <- @fixtures["cases"] do
      cards =
        Enum.map(example["plays"], fn [key, kind] ->
          Card.new(
            key,
            Quantity.literal(:energy, 0),
            if(kind == "attack", do: :attack, else: :skill),
            Program.sequence([])
          )
        end)

      copies =
        Map.new(cards, &{&1.key, &1.key}) |> Map.merge(%{"idle-a" => "idle", "idle-b" => "idle"})

      catalog = Catalog.new(cards ++ [idle()], copies)
      initial = state(Zones.new(hand: Enum.map(cards, & &1.key) ++ ["idle-a", "idle-b"]))

      played =
        Enum.reduce(cards, initial, fn card, s ->
          {next, _} = CardPlay.play(s, catalog, "p", Action.play_card(card.key))
          next
        end)

      next =
        Enum.reduce(Enum.take(["idle-a", "idle-b"], example["discards"]), played, fn copy, s ->
          {next, _} =
            CardMove.resolve(s, CardMove.new("p", copy, :hand, :discard, :manual_discard))

          next
        end)

      stats = TurnStats.get(next, "p")
      assert stats.cards_played == example["cards_played"]
      assert stats.attacks_played == example["attacks_played"]
      assert stats.manual_discards == example["manual_discards"]
      assert stats.skills_played == stats.cards_played - stats.attacks_played
      assert Codec.decode_state(Codec.encode_state(next)) == next
    end
  end

  test "one multi-hit Attack is one play but two hits; cleanup and end-turn discards are not manual" do
    c =
      Card.new(
        "hit",
        Quantity.literal(:energy, 0),
        :attack,
        Program.hits(
          Target.relative(:self),
          [Target.relative(:target)],
          [Quantity.literal(:damage, 1)],
          Quantity.literal(:count, 2)
        ),
        target: :enemy
      )

    catalog = Catalog.new([c, idle()], %{"copy" => "hit", "a" => "idle"})

    {next, _} =
      CardPlay.play(
        state(Zones.new(hand: ["copy", "a"])),
        catalog,
        "p",
        Action.play_card("copy", "e")
      )

    assert TurnStats.get(next, "p").cards_played == 1
    assert TurnStats.get(next, "p").attacks_played == 1
    assert TurnStats.get(next, "p").hits_dealt == 2
    {next, _} = CardMove.resolve(next, CardMove.new("p", "a", :hand, :discard, :end_turn))
    assert TurnStats.get(next, "p").manual_discards == 0
    reset = Reactions.reset_turn(next)
    assert TurnStats.get(reset, "p") == TurnStats.new()
  end

  test "printed resource reads exclude the current card and completed-play conditions include it" do
    own = Target.relative(:self)

    c =
      Card.new(
        "counter",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.gain_block(own, Quantity.as(:block, Quantity.turn_stat(own, :cards_played)))
      )

    catalog = Catalog.new([c], %{"one" => "counter", "two" => "counter"})
    initial = state(Zones.new(hand: ["one", "two"]))
    {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("one"))
    assert State.actor!(one, "p").block == 0
    {two, trace} = CardPlay.play(one, catalog, "p", Action.play_card("two"))
    assert State.actor!(two, "p").block == 1

    assert CardPlay.preview(one, catalog, "p", Action.play_card("two")) == %{
             observation: State.observe(two),
             trace: trace
           }

    assert Quantity.evaluate(Quantity.turn_stat("p", :cards_played), two) == 2
    assert Codec.decode_card(Codec.encode_card(c)) == c
  end

  test "cleanup event windows update all counters before their conditions are matched" do
    c =
      Card.new("exhaust", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        destination: :exhaust
      )

    catalog = Catalog.new([c], %{"copy" => "exhaust"})

    condition =
      Condition.compare(:eq, Quantity.turn_stat("p", :cards_played), Quantity.literal(:count, 1))

    s =
      state(Zones.new(hand: ["copy"]))
      |> Reactions.register(
        "observe-completed",
        Trigger.new(:card_exhausted, Effect.gain_energy("p", Quantity.literal(:energy, 1)),
          condition: condition
        )
      )

    {queued, _} = CardPlay.play(s, catalog, "p", Action.play_card("copy"))
    assert TurnStats.get(queued, "p").cards_exhausted == 1
    [id] = Reactions.available(queued)
    {next, _} = Reactions.resolve(queued, id)
    assert State.actor!(next, "p").energy == 1
  end

  test "draw counters follow actual successful draws and reset cannot overtake a decision" do
    initial = state(Zones.new(draw: ["a", "b"], known_top: ["b", "a"]))
    rule = Effect.draw("p", Quantity.literal(:count, 5))
    {next, trace} = Program.run(initial, rule)
    assert TurnStats.get(next, "p").cards_drawn == 2
    assert Program.preview(initial, rule) == %{observation: State.observe(next), trace: trace}
    assert TurnStats.get(Reactions.reset_turn(next), "p").cards_drawn == 0

    choice =
      ChooseCards.new(
        "p",
        :hand,
        Quantity.literal(:count, 1),
        Quantity.literal(:count, 1),
        CardMove.new("p", CardRef.relative(:chosen), :hand, :discard, :manual_discard)
      )

    {waiting, _} = Program.run(next, choice)
    assert_raise ArgumentError, fn -> Reactions.reset_turn(waiting) end

    bad =
      Codec.encode_state(next)
      |> :json.decode()
      |> put_in(["payload", "turn_stats", "p", "cards_drawn"], -1)

    assert_raise ArgumentError, fn ->
      Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
    end
  end
end
