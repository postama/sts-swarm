defmodule Spire.ExhaustSupplyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardAbilities,
    CardMove,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Powers.FeelNoPain

  defp supply_card do
    Card.new("supply-card", Quantity.literal(:energy, 1), :status, Program.sequence([]),
      destination: :exhaust,
      exhaust_destination: :supply
    )
  end

  defp build(hand, options \\ []) do
    catalog =
      Catalog.new(Cards.definitions() ++ [supply_card()], %{
        "s" => "supply-card",
        "ordinary" => "BGDefend_R",
        "purity" => "BGPurity",
        "fiend" => "BGFiend Fire"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(Keyword.merge(options, hand: hand)))

    {state, _} =
      Program.run(
        state,
        PowerChange.new(:apply_power, "p", FeelNoPain.definition(), Quantity.literal(:count, 1))
      )

    {state, catalog}
  end

  defp drain(state, catalog) do
    case Reactions.available(state) do
      [] -> state
      [id | _] -> state |> Reactions.resolve(id, catalog: catalog) |> elem(0) |> drain(catalog)
    end
  end

  test "paid and free status cleanup return the same copy and still trigger Exhaust once" do
    for free <- [false, true] do
      {initial, catalog} = build(["s"], retained: ["s"], retain_grants: ["s"])

      {next, trace} =
        if free,
          do: Program.run(initial, Autoplay.new("p", "s", :hand), catalog: catalog),
          else: CardPlay.play(initial, catalog, "p", Action.play_card("s"))

      assert State.actor!(next, "p").energy == if(free, do: 3, else: 2)
      assert State.zones!(next, "p").supply == ["s"]
      assert State.zones!(next, "p").exhaust == []
      assert State.zones!(next, "p").retained == []
      assert State.zones!(next, "p").retain_grants == []
      assert length(Reactions.available(next)) == 1
      assert State.actor!(drain(next, catalog), "p").block == 1
      assert Codec.decode_state(Codec.encode_state(next)) == next

      if not free,
        do:
          assert(
            CardPlay.preview(initial, catalog, "p", Action.play_card("s")) == %{
              observation: State.observe(next),
              trace: trace
            }
          )
    end
  end

  test "simultaneous chosen Exhaust separates physical destinations before abilities" do
    {initial, catalog} = build(["purity", "s", "ordinary"])
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("purity"))
    {next, _} = Choices.resolve(waiting, ["s", "ordinary"], combat: true)
    assert State.zones!(next, "p").supply == ["s"]
    assert State.zones!(next, "p").exhaust == ["ordinary", "purity"]
    assert length(next.reactions.pending) == 3
    assert length(Reactions.available(next)) == 2
    assert State.actor!(drain(next, catalog), "p").block == 3
  end

  test "whole-hand Exhaust counts returned copies for Fiend Fire without making them recoverable" do
    {initial, catalog} = build(["fiend", "s", "ordinary"])
    {next, _} = CardPlay.play(initial, catalog, "p", Action.play_card("fiend", "e"))
    assert State.actor!(next, "e").hp == 98
    assert State.zones!(next, "p").supply == ["s"]
    assert State.zones!(next, "p").exhaust == ["ordinary", "fiend"]
    assert State.actor!(drain(next, catalog), "p").block == 3
    synced = CardAbilities.sync(next, catalog, "p")
    assert CardPlay.legal_actions(synced, catalog, "p") == []
  end

  test "catalog metadata applies to direct public-zone moves and survives exchange" do
    {initial, catalog} = build([], discard: ["s"])
    rule = CardMove.new("p", "s", :discard, :exhaust)
    {next, result} = CardMove.resolve(initial, rule, catalog: catalog)
    assert {result.to, result.destination} == {:exhaust, :supply}
    assert State.zones!(next, "p").supply == ["s"]
    assert Card.mechanics(%{supply_card() | key: "renamed"}) == Card.mechanics(supply_card())
    assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
  end
end
