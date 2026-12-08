defmodule Spire.EstablishmentTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardCost,
    Catalog,
    Codec,
    Combat,
    Die,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual card plays preserve pending source stacks and active Power fixtures verify every payment" do
    assert Spire.CatalogFixture.verify(Cards.Establishment, "establishment_card") == 16

    assert Spire.CardDiscountFixture.verify(
             "establishment_power",
             Powers.Establishment.definition()
           ) == 360

    assert Powers.fetch!("BGEstablishmentPower") == Powers.Establishment.definition()
    for card <- Cards.Establishment.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  defp setup_combat(hand, retained, draw \\ []) do
    probe =
      Card.new("probe", Quantity.literal(:energy, 5), :skill, Program.sequence([]), retain: true)

    catalog =
      Catalog.new(Cards.Establishment.definitions() ++ [Cards.Protect.base(), probe], %{
        "base" => "BGEstablishment",
        "up" => "BGEstablishment+",
        "protect" => "BGProtect",
        "old" => "probe",
        "new" => "probe"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: hand, retained: retained, draw: draw))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
      phase: :play,
      turn: 1,
      hand_size: 2
    )
  end

  defp resolve_start(combat) do
    assert combat.phase == :play
    [{:reaction, id}] = Combat.legal_actions(combat)
    {next, _} = Combat.step(Codec.decode_combat(Codec.encode_combat(combat)), {:reaction, id})
    next
  end

  defp cost(combat, copy) do
    card = Catalog.card!(combat.catalog, copy)

    CardCost.effective(card.cost, combat.state, "p", card, copy)
    |> Quantity.evaluate(combat.state)
  end

  test "both variants start next turn, after draw and die, then pay the discounted Protect cost" do
    for {copy, discount} <- [{"base", 1}, {"up", 2}] do
      combat = setup_combat([copy, "protect"], ["protect"])
      {played, _} = Combat.step(combat, {:play, Action.play_card(copy)})
      assert cost(played, "protect") == 2
      assert State.zones!(played.state, "p").cost_discounts == %{}
      {waiting, _} = Combat.step(played, :end_turn)
      assert waiting.turn == 2
      assert waiting.state.die.locked
      assert State.zones!(waiting.state, "p").cost_discounts == %{}
      ready = resolve_start(waiting)
      assert cost(ready, "protect") == 2 - discount
      assert State.zones!(ready.state, "p").cost_discounts == %{"protect" => discount}
      energy = State.actor!(ready.state, "p").energy
      {done, _} = Combat.step(ready, {:play, Action.play_card("protect")})
      assert State.actor!(done.state, "p").energy == energy - (2 - discount)
      assert State.actor!(done.state, "p").block == 3
      assert State.zones!(done.state, "p").cost_discounts == %{}
    end
  end

  test "stacked physical Powers snapshot only old retained copies and renew once each round" do
    combat = setup_combat(["base", "up", "old"], [], ["new"])
    {combat, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("up")})
    {waiting, _} = Combat.step(combat, :end_turn)
    assert State.zones!(waiting.state, "p").hand == ["old", "new"]
    ready = resolve_start(waiting)
    assert ready.state.powers["p"]["BGEstablishmentPower"].stacks == 3
    assert {cost(ready, "old"), cost(ready, "new")} == {2, 5}
    assert State.zones!(ready.state, "p").powers == ["base", "up"]
    {waiting, _} = Combat.step(ready, :end_turn)
    assert State.zones!(waiting.state, "p").cost_discounts == %{}
    again = resolve_start(waiting)
    assert again.turn == 3
    assert State.zones!(again.state, "p").cost_discounts == %{"old" => 3, "new" => 3}
  end
end
