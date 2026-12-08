defmodule Spire.CardMoveTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    CardRef,
    Catalog,
    Codec,
    Condition,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/card_move.json") |> File.read!() |> :json.decode()
  @zones %{"hand" => :hand, "draw" => :draw, "discard" => :discard, "exhaust" => :exhaust}
  @reasons %{"effect" => :effect, "manual_discard" => :manual_discard}

  defp state(zones) do
    State.new(
      %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 10, 10)},
      42
    )
    |> State.put_zones("p", zones)
  end

  test "basic transfers and retention memory agree with 15 Python reference cases" do
    for example <- @fixtures["cases"] do
      options = Enum.map(example["before"], fn {name, copies} -> {@zones[name], copies} end)
      initial = state(Zones.new(options ++ [retained: example["before"]["hand"]]))

      move =
        CardMove.new(
          "p",
          example["copy"],
          @zones[example["from"]],
          @zones[example["to"]],
          @reasons[example["reason"]]
        )

      assert Codec.decode_rule(Codec.encode_rule(move)) == move
      {next, trace} = Program.run(initial, move)
      assert Program.preview(initial, move) == %{observation: State.observe(next), trace: trace}
      zones = State.zones!(next, "p")

      for {name, copies} <- example["after"],
          do: assert(Map.fetch!(zones, @zones[name]) == copies)

      assert zones.retained == example["retained"]
      assert next.rng == initial.rng

      assert Enum.sort(Enum.flat_map(CardMove.zones(), &Map.fetch!(zones, &1))) ==
               Enum.sort(List.flatten(Map.values(example["before"])))

      assert State.zones!(initial, "p").hand == example["before"]["hand"]
    end
  end

  test "manual discard, end-turn discard and cleanup produce distinct reaction events" do
    for {from, to, reason, expected} <- [
          {:hand, :discard, :manual_discard, ["discard", "manual", "move"]},
          {:hand, :discard, :end_turn, ["discard", "move"]},
          {:playing, :discard, :cleanup, ["move"]},
          {:playing, :exhaust, :cleanup, ["exhaust", "move"]}
        ] do
      initial = state(Zones.new([{from, ["copy"]}]))

      initial =
        Enum.reduce(
          [
            {"discard", :card_discarded},
            {"manual", :manual_card_discarded},
            {"move", :card_moved},
            {"exhaust", :card_exhausted}
          ],
          initial,
          fn {id, event}, s ->
            Reactions.register(
              s,
              id,
              Trigger.new(event, Effect.gain_block("p", Quantity.literal(:block, 1)))
            )
          end
        )

      {next, _} = CardMove.resolve(initial, CardMove.new("p", "copy", from, to, reason))
      assert Enum.map(next.reactions.pending, & &1.trigger) |> Enum.sort() == expected
      assert length(Enum.uniq(Enum.map(next.reactions.pending, & &1.batch))) == 1
    end
  end

  test "typed card bindings and location predicates survive nested rules and JSON exchange" do
    owner = Target.relative(:self)
    copy = CardRef.relative(:chosen)

    rule =
      Program.conditional(
        Condition.card_in(owner, copy, :hand),
        CardMove.new(owner, copy, :hand, :exhaust)
      )

    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    bound = Program.bind_targets(rule, %{self: "p", chosen_card: "c"})
    initial = state(Zones.new(hand: ["c", "other"], retained: ["c"]))
    {next, _} = Program.run(initial, bound)
    assert State.zones!(next, "p").exhaust == ["c"]
    assert State.zones!(next, "p").retained == []
    {again, trace} = Program.run(next, bound)
    assert again == next
    assert trace == []
    assert_raise ArgumentError, fn -> Condition.card_in("p", "c", :draw) end
    assert_raise KeyError, fn -> Program.bind_targets(rule, %{self: "p"}) end
  end

  test "preview stops before hidden-source membership and order are inspected" do
    rule = CardMove.new("p", "secret", :draw, :hand)
    a = state(Zones.new(draw: ["secret", "a"]))
    b = state(Zones.new(draw: ["b", "a"]))
    c = state(Zones.new(draw: ["a", "secret"]))
    preview = Program.preview(a, rule)
    assert preview.status == :requires_chance
    assert preview == Program.preview(b, rule)
    assert preview == Program.preview(c, rule)
    assert State.zones!(a, "p").draw == ["secret", "a"]
    assert_raise ArgumentError, fn -> Program.run(b, rule) end
  end

  test "draw-top placement is deterministic without exposing other draw order" do
    rule = CardMove.new("p", "c", :discard, :draw)
    a = state(Zones.new(discard: ["c"], draw: ["a", "b"]))
    b = state(Zones.new(discard: ["c"], draw: ["b", "a"]))
    assert Program.preview(a, rule) == Program.preview(b, rule)
    {next, _} = Program.run(a, rule)
    assert State.zones!(next, "p").draw == ["a", "b", "c"]
    {reordered, _} = Program.run(next, CardMove.new("p", "a", :draw, :draw))
    assert State.zones!(reordered, "p").draw == ["b", "c", "a"]
  end

  test "a printed self-move is not duplicated or exhausted again during card cleanup" do
    body = CardMove.new(Target.relative(:self), CardRef.relative(:source), :playing, :exhaust)
    card = Card.new("definition", Quantity.literal(:energy, 1), :skill, body)
    renamed = %{card | key: "renamed"}
    assert Card.mechanics(card) == Card.mechanics(renamed)
    assert Codec.decode_card(Codec.encode_card(card)) == card
    catalog = Catalog.new([card], %{"physical-copy" => "definition"})
    initial = state(Zones.new(hand: ["physical-copy"], retained: ["physical-copy"]))

    initial =
      Reactions.register(
        initial,
        "exhaust",
        Trigger.new(
          :card_exhausted,
          Effect.gain_block("p", Quantity.literal(:block, 1))
        )
      )

    action = Action.play_card("physical-copy")
    {next, trace} = CardPlay.play(initial, catalog, "p", action)

    assert CardPlay.preview(initial, catalog, "p", action) == %{
             observation: State.observe(next),
             trace: trace
           }

    assert State.zones!(next, "p") == Zones.new(exhaust: ["physical-copy"])
    assert length(next.reactions.pending) == 1
    assert List.last(trace).destination == :exhaust
    assert List.last(trace).movement == nil
    assert Codec.decode_state(Codec.encode_state(next)) == next
  end

  test "invalid movements fail before mutating physical zones" do
    initial = state(Zones.new(hand: ["c"]))

    assert_raise ArgumentError, fn ->
      CardMove.resolve(initial, CardMove.new("p", "c", :discard, :hand))
    end

    assert_raise ArgumentError, fn -> CardMove.new("p", "c", :hand, :hand) end
    assert_raise ArgumentError, fn -> CardMove.new("p", "c", :discard, :hand, :manual_discard) end
    assert_raise ArgumentError, fn -> CardMove.new("p", "c", :discard, :exhaust, :ethereal) end
    assert State.zones!(initial, "p").hand == ["c"]
  end
end
