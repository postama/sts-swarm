defmodule Spire.CardFilterTest do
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
    Program,
    Quantity,
    State,
    Zones
  }

  defp card(key, options \\ []),
    do: Card.new(key, Quantity.literal(:energy, 0), :skill, Program.sequence([]), options)

  defp setup_case(hidden \\ "hidden-a") do
    allowed = card("allowed")
    blocked = card("blocked", recoverable_from_exhaust: false)
    attack = Card.new("attack", Quantity.literal(:energy, 0), :attack, Program.sequence([]))

    catalog =
      Catalog.new([allowed, blocked, attack], %{
        "a" => "allowed",
        "b" => "blocked",
        "attack" => "attack",
        hidden => "blocked"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(exhaust: ["a", "b"], hand: ["attack"], draw: [hidden]))

    {state, catalog}
  end

  defp recovery do
    ChooseCards.new(
      "p",
      :exhaust,
      Quantity.literal(:count, 1),
      Quantity.literal(:count, 2),
      CardMove.new("p", CardRef.relative(:chosen), :exhaust, :hand),
      filter:
        CardFilter.all([CardFilter.kind(:skill), CardFilter.flag(:recoverable_from_exhaust)])
    )
  end

  test "typed predicates filter candidates before clamping bounds and preserve copy identity" do
    {state, catalog} = setup_case()
    rule = recovery()
    {waiting, trace} = Program.run(state, rule, catalog: catalog)
    assert Choices.available(waiting) == [["a"]]
    assert waiting.pending_choice.maximum == 1

    assert Program.preview(state, rule, catalog: catalog) ==
             %{status: :requires_choice, observation: State.observe(waiting), trace: trace}

    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
    {done, _} = Choices.resolve(waiting, ["a"])
    assert State.zones!(done, "p").exhaust == ["b"]
    assert State.zones!(done, "p").hand == ["attack", "a"]
    assert_raise ArgumentError, fn -> Choices.resolve(waiting, ["b"]) end
    assert_raise ArgumentError, fn -> Program.run(state, rule) end
  end

  test "all/any/not operate on traits and renaming a card cannot change eligibility" do
    filter =
      CardFilter.all([
        CardFilter.any([CardFilter.kind(:attack), CardFilter.kind(:skill)]),
        CardFilter.negate(CardFilter.flag(:recoverable_from_exhaust, false))
      ])

    c = card("one", retain: true)
    assert CardFilter.evaluate(filter, c)
    assert CardFilter.evaluate(filter, %{c | key: "other"})
    refute CardFilter.evaluate(filter, card("one", recoverable_from_exhaust: false))
    assert Codec.decode_card(Codec.encode_card(c)) == c
    refute CardFilter.evaluate(CardFilter.any([]), c)
  end

  test "private catalog snapshots keep nested filtered continuations independently resumable" do
    {state, catalog} = setup_case()

    first =
      ChooseCards.new(
        "p",
        :hand,
        Quantity.literal(:count, 1),
        Quantity.literal(:count, 1),
        CardMove.new("p", CardRef.relative(:chosen), :hand, :exhaust)
      )

    {waiting, _} = Program.run(state, Program.sequence([first, recovery()]), catalog: catalog)
    restored = Codec.decode_state(Codec.encode_state(waiting))
    {next, _} = Choices.resolve(restored, ["attack"])
    assert Choices.available(next) == [["a"]]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(next)), ["a"])
    assert State.zones!(done, "p").exhaust == ["b", "attack"]
    assert State.zones!(done, "p").hand == ["a"]
  end

  test "changing hidden catalog contents does not change public choices or observations" do
    {a, ca} = setup_case("hidden-a")
    {b, cb} = setup_case("hidden-b")
    {a, _} = Program.run(a, recovery(), catalog: ca)
    {b, _} = Program.run(b, recovery(), catalog: cb)
    assert State.observe(a) == State.observe(b)
    assert Choices.available(a) == Choices.available(b)
    assert Codec.encode_state(a) != Codec.encode_state(b)
    refute Map.has_key?(State.observe(a).pending_choice, :catalog)
  end

  test "worker decoding rejects an ineligible candidate and silently dropped filter" do
    {state, catalog} = setup_case()
    {waiting, _} = Program.run(state, recovery(), catalog: catalog)
    document = Codec.encode_state(waiting) |> :json.decode()
    bad = put_in(document, ["payload", "pending_choice", "candidates"], ["b"])

    assert_raise ArgumentError, fn ->
      Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
    end

    rule = Codec.encode_rule(recovery()) |> :json.decode()
    bad = put_in(rule, ["payload"], Map.delete(rule["payload"], "filter"))

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end
  end
end
