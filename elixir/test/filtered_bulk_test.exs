defmodule Spire.FilteredBulkTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardFilter,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  defp catalog do
    cards =
      for {key, kind} <- [
            {"skill-name", :attack},
            {"attack-name", :skill},
            {"power", :power},
            {"status", :status},
            {"curse", :curse}
          ] do
        Card.new(key, Quantity.literal(:energy, 0), kind, Program.sequence([]))
      end

    Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))
  end

  defp state(hand),
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: hand, retained: hand))

  test "filtered Exhaust preserves Attacks and computes the moved count from public resources" do
    hand = ["skill-name", "attack-name", "power", "status", "curse"]
    own = Target.relative(:self)
    filter = CardFilter.negate(CardFilter.kind(:attack))
    moved = Quantity.subtract(Quantity.saved(:count), Quantity.resource(own, :hand_count))

    rule =
      Program.snapshot(
        Quantity.resource(own, :hand_count),
        Program.sequence([
          Program.transfer_all(own, :hand, :exhaust, :effect, filter: filter),
          Effect.gain_block(own, Quantity.as(:block, moved))
        ])
      )
      |> Program.bind_targets(%{self: "p"})

    {next, trace} =
      Program.run(state(hand), Codec.decode_rule(Codec.encode_rule(rule)), catalog: catalog())

    assert State.zones!(next, "p").hand == ["skill-name"]
    assert State.zones!(next, "p").exhaust == ["attack-name", "power", "status", "curse"]
    assert State.zones!(next, "p").retained == ["skill-name"]
    assert State.actor!(next, "p").block == 4
    assert TurnStats.get(next, "p").cards_exhausted == 4

    assert Program.preview(state(hand), rule, catalog: catalog()) == %{
             observation: State.observe(next),
             trace: trace
           }

    assert_raise ArgumentError, fn -> Program.run(state(hand), rule) end
  end

  test "empty matches leave zones and counters unchanged; filters work on other public zones" do
    filter = CardFilter.kind(:skill)
    rule = Program.transfer_all("p", :hand, :exhaust, :effect, filter: filter)
    {same, trace} = Program.run(state(["skill-name"]), rule, catalog: catalog())
    assert same == state(["skill-name"])
    assert trace == []
    initial = state([]) |> State.put_zones("p", Zones.new(discard: ["skill-name", "attack-name"]))

    {next, _} =
      Program.run(initial, Program.transfer_all("p", :discard, :exhaust, :effect, filter: filter),
        catalog: catalog()
      )

    assert State.zones!(next, "p").discard == ["skill-name"]
    assert State.zones!(next, "p").exhaust == ["attack-name"]
    encoded = Codec.encode_rule(rule) |> :json.decode()
    bad = update_in(encoded, ["payload"], &Map.delete(&1, "filter"))

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(bad) |> IO.iodata_to_binary())
    end
  end
end
