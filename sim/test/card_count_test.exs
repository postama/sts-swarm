defmodule Spire.CardCountTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardFilter,
    CardMove,
    CardRef,
    Catalog,
    ChooseCards,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  defp setup_state do
    attack = Card.new("attack", Quantity.literal(:energy, 0), :attack, Program.sequence([]))
    skill = Card.new("skill", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new([attack, skill], %{
        "a" => "attack",
        "b" => "attack",
        "s" => "skill",
        "d" => "attack"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
      |> State.put_zones("p", Zones.new(hand: ["a", "s", "b"], draw: ["d"]))

    {state, catalog}
  end

  defp reward, do: Effect.gain_block("p", Quantity.as(:block, Quantity.saved(:count)))

  test "filtered counts include distinct physical copies, exclude hidden piles and stay captured after movement" do
    {state, catalog} = setup_state()

    rule =
      Program.snapshot(
        Quantity.card_count(
          Target.relative(:self),
          :hand,
          CardFilter.kind(:attack)
        ),
        Program.sequence([
          CardMove.new("p", "a", :hand, :discard),
          reward()
        ])
      )
      |> Program.bind_targets(%{self: "p"})

    rule = Codec.decode_rule(Codec.encode_rule(rule))
    {done, trace} = Program.run(state, rule, catalog: catalog)
    assert State.actor!(done, "p").block == 2
    assert State.zones!(done, "p").hand == ["s", "b"]
    assert done.rng == state.rng

    assert Program.preview(state, rule, catalog: catalog) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert Program.mechanics(rule).quantity.filter == %{op: :kind, kind: :attack}

    assert Program.mechanics(rule).body.effects |> List.last() |> Map.fetch!(:amount) == %{
             op: :as,
             unit: :block,
             input: %{op: :saved, unit: :count}
           }

    # Hidden draw identities/order have no bearing on the counted public hand.
    hidden = State.put_zones(state, "p", Zones.new(hand: ["a", "s", "b"], draw: ["unknown"]))

    assert Program.preview(hidden, rule, catalog: catalog) ==
             Program.preview(state, rule, catalog: catalog)
  end

  test "all public zones count and empty or negated filters produce ordinary zero counts" do
    {state, catalog} = setup_state()

    for zone <- [:hand, :discard, :exhaust, :playing, :powers] do
      state = State.put_zones(state, "p", Zones.new([{zone, ["a", "s", "b"]}]))

      for {filter, expected} <- [
            {CardFilter.all([]), 3},
            {CardFilter.kind(:attack), 2},
            {CardFilter.negate(CardFilter.kind(:attack)), 1},
            {CardFilter.kind(:curse), 0}
          ] do
        {done, _} =
          Program.run(state, Program.snapshot(Quantity.card_count("p", zone, filter), reward()),
            catalog: catalog
          )

        assert State.actor!(done, "p").block == expected
      end
    end

    {done, _} =
      Program.run(
        state,
        Program.snapshot(Quantity.card_count("p", :exhaust, CardFilter.all([])), reward())
      )

    assert State.actor!(done, "p").block == 0

    assert_raise ArgumentError, fn ->
      Program.run(
        state,
        Program.snapshot(Quantity.card_count("p", :exhaust, CardFilter.kind(:attack)), reward())
      )
    end
  end

  test "nested count snapshots own their saved scope and survive serialized choice continuations" do
    {state, catalog} = setup_state()

    choose =
      ChooseCards.new(
        "p",
        :hand,
        Quantity.literal(:count, 1),
        Quantity.literal(:count, 1),
        CardMove.new("p", CardRef.relative(:chosen), :hand, :discard)
      )

    rule =
      Program.snapshot(
        Quantity.literal(:count, 5),
        Program.sequence([
          Program.snapshot(
            Quantity.card_count(
              "p",
              :hand,
              CardFilter.kind(:attack)
            ),
            Program.sequence([
              choose,
              reward(),
              Program.snapshot(
                Quantity.card_count("p", :discard, CardFilter.kind(:attack)),
                reward()
              ),
              reward()
            ])
          ),
          reward()
        ])
      )

    {waiting, _} = Program.run(state, rule, catalog: catalog)
    waiting = Codec.decode_state(Codec.encode_state(waiting))
    {done, trace} = Choices.resolve(waiting, ["a"])
    # Outer count 5; hand snapshot 2 survives choosing a; inner discard count 1.
    assert State.actor!(done, "p").block == 2 + 1 + 2 + 5
    assert Choices.preview(waiting, ["a"]) == %{observation: State.observe(done), trace: trace}
  end

  test "live filtered counts change after movement and on each repeat iteration" do
    {state, catalog} = setup_state()
    count = Quantity.card_count(Target.relative(:self), :hand, CardFilter.kind(:attack))
    assert Quantity.mechanics(count).filter == %{op: :kind, kind: :attack}
    count = Quantity.bind_targets(count, %{self: "p"})
    assert Quantity.evaluate(count, state, catalog) == 2

    body =
      Program.sequence([
        Effect.gain_block("p", Quantity.as(:block, count)),
        ChooseCards.new(
          "p",
          :hand,
          Quantity.literal(:count, 1),
          Quantity.literal(:count, 1),
          CardMove.new("p", CardRef.relative(:chosen), :hand, :discard),
          filter: CardFilter.kind(:attack)
        )
      ])

    rule = Program.repeat(Quantity.literal(:count, 2), body)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    {waiting, _} = Program.run(state, rule, catalog: catalog)
    assert State.actor!(waiting, "p").block == 2
    waiting = Codec.decode_state(Codec.encode_state(waiting))
    {waiting, _} = Choices.resolve(waiting, ["a"])
    assert State.actor!(waiting, "p").block == 3
    {done, _} = Choices.resolve(waiting, ["b"])
    assert Quantity.evaluate(count, done, catalog) == 0
    assert State.actor!(done, "p").block == 3
  end

  test "event binding remains independent and strict decoding rejects hidden-zone requests" do
    {state, catalog} = setup_state()

    rule =
      Program.snapshot(
        Quantity.card_count(
          "p",
          :hand,
          CardFilter.kind(:attack)
        ),
        Program.sequence([
          reward(),
          Effect.gain_energy("p", Quantity.as(:energy, Quantity.event_amount(:count)))
        ])
      )
      |> Program.bind(Quantity.literal(:count, 3))

    {done, _} = Program.run(state, rule, catalog: catalog)
    assert {State.actor!(done, "p").block, State.actor!(done, "p").energy} == {2, 3}

    assert_raise ArgumentError, fn ->
      apply(Quantity, :card_count, ["p", :draw, CardFilter.all([])])
    end

    document = :json.decode(Codec.encode_rule(rule))
    malformed = put_in(document, ["payload", "quantity", "zone"], "draw")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(malformed) |> IO.iodata_to_binary())
    end
  end
end
