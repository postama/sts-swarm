defmodule Spire.SelectedHitsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    SelectedHits,
    State,
    Target,
    Zones
  }

  test "192 actual source probe paths verify target switching, modifiers and cleanup after every hit" do
    definitions =
      for n <- [2, 3] do
        body =
          SelectedHits.new(
            Target.relative(:self),
            Target.relative(:target),
            List.duplicate(Quantity.literal(:damage, 1), n)
          )

        Card.new("probe-#{n}", Quantity.literal(:energy, 3), :attack, body, target: :enemy)
      end

    assert Spire.SelectedHitFixture.verify(definitions, "selected_hits") == 192
    for card <- definitions, do: assert(Codec.decode_card(Codec.encode_card(card)) == card)
  end

  test "captured attack modifiers survive serialized decisions without consuming status early" do
    body =
      SelectedHits.new(
        Target.relative(:self),
        Target.relative(:target),
        List.duplicate(Quantity.literal(:damage, 1), 3)
      )

    card = Card.new("probe", Quantity.literal(:energy, 0), :attack, body, target: :enemy)
    catalog = Catalog.new([card], %{"c" => "probe"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 2, weak: 2),
        "a" => Actor.new(:enemy, 100, 100, vulnerable: 2),
        "b" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["c"]))

    {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("c", "a"))
    assert State.actor!(one, "p").weak == 2
    assert State.actor!(one, "a").vulnerable == 2
    # A worker exchange preserves the captured quantities and the continuation.
    one = Codec.decode_state(Codec.encode_state(one))
    actor = State.actor!(one, "p")
    one = State.put_actor(one, "p", %{actor | strength: 8}) |> State.put_stance("p", :wrath)
    {two, _} = Choices.resolve(one, "b", combat: true)
    {done, trace} = Choices.resolve(two, "a", combat: true)
    assert State.actor!(done, "a").hp == 94
    assert State.actor!(done, "b").hp == 98
    assert State.actor!(done, "p").weak == 1
    assert State.actor!(done, "a").vulnerable == 1
    assert Enum.count(trace, &(&1.op == :remove_weak)) == 1
    assert Enum.find(trace, &(&1.op == :hit)).strength_bonus == 2
    assert Enum.find(trace, &(&1.op == :hit)).stance_bonus == 0
    assert State.zones!(done, "p").discard == ["c"]
  end

  test "lethal first hit still consumes the Attack status and completes physical cleanup" do
    body =
      Program.sequence([
        SelectedHits.new(
          Target.relative(:self),
          Target.relative(:target),
          List.duplicate(Quantity.literal(:damage, 3), 3)
        ),
        Effect.lose_hp(Target.relative(:self), Quantity.literal(:hp, 3))
      ])

    card = Card.new("probe", Quantity.literal(:energy, 0), :attack, body, target: :enemy)
    catalog = Catalog.new([card], %{"c" => "probe"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, weak: 2), "a" => Actor.new(:enemy, 1, 10)})
      |> State.put_zones("p", Zones.new(hand: ["c"]))

    {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("c", "a"))
    assert State.outcome(done) == :won
    assert done.pending_choice == nil
    assert State.actor!(done, "p").weak == 1
    assert State.actor!(done, "p").hp == 10
    assert State.zones!(done, "p").discard == ["c"]
  end

  test "worker snapshots reject incompatible modifier units and malformed Vulnerable captures" do
    rule =
      SelectedHits.new("p", "a", [Quantity.literal(:damage, 1), Quantity.literal(:damage, 1)])

    state = State.new(%{"p" => Actor.new(:player, 10, 10), "a" => Actor.new(:enemy, 10, 10)})
    {waiting, _} = Program.run(state, rule)
    document = Codec.encode_state(waiting) |> :json.decode()

    for bad <- [
          put_in(
            document,
            ["payload", "pending_choice", "spec", "body", "modifiers", "strength", "unit"],
            "hp"
          ),
          put_in(document, ["payload", "pending_choice", "spec", "body", "vulnerability", "a"], 1)
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
      end
    end
  end
end
