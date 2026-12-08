defmodule Spire.CardEconomyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardCost,
    CardEconomy,
    CardMove,
    CardRef,
    Catalog,
    Codec,
    Program,
    Quantity,
    State,
    Zones
  }

  test "cost queries bind the physical source and play context before evaluating against the catalog" do
    blank = Program.sequence([])
    source_in_hand = Spire.Condition.card_in("p", CardRef.relative(:source), :hand)
    amount = Quantity.card_count("p", :hand, Spire.CardFilter.kind(:skill))
    retained = Quantity.played_card(:retained_last_turn)

    cost =
      Quantity.conditional(
        source_in_hand,
        Quantity.as(:energy, Quantity.add(amount, retained)),
        Quantity.literal(:energy, 0)
      )

    variable = Card.new("variable", cost, :skill, blank)
    paid = Card.new("paid", Quantity.literal(:energy, 3), :skill, blank)
    catalog = Catalog.new([variable, paid], %{"a" => variable.key, "b" => paid.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["a", "b"], retained: ["a"], free_grants: ["b"]))

    assert CardEconomy.current_cost(state, "p", "a", catalog) == 3
    assert CardCost.order_copies(["b", "a"], state, catalog, "p") == ["a", "b"]
  end

  test "Snecko's next-card price takes precedence over all four free-play sources" do
    alias Spire.{Action, CardPlay, PowerChange}
    alias Spire.Content.BoardGame.{Cards, Powers}

    for {source, next_card} <- [
          {Cards.Madness.base(), Cards.DefendRed.base()},
          {Cards.Swivel.base(), Cards.Bludgeon.base()},
          {Cards.Corruption.base(), Cards.DefendRed.base()},
          {Cards.BulletTime.base(), Cards.DefendRed.base()}
        ] do
      catalog = Catalog.new([source, next_card], %{"free" => source.key, "next" => next_card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["free", "next"]))

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("free"))
      assert CardEconomy.current_cost(state, "p", "next", catalog) == 0

      confusion =
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Confusion.definition(),
          Quantity.literal(:count, 2)
        )

      {state, _} = PowerChange.resolve(state, confusion)
      assert CardEconomy.current_cost(state, "p", "next", catalog) == 2

      target = if next_card.target == :enemy, do: "e"
      play = Action.play_card("next", target)
      player = State.actor!(state, "p")

      refute play in CardPlay.legal_actions(
               State.put_actor(state, "p", %{player | energy: 1}),
               catalog,
               "p"
             )

      {done, _} = CardPlay.play(state, catalog, "p", play)
      assert State.actor!(done, "p").energy == player.energy - 2
      refute Map.has_key?(Map.get(done.powers, "p", %{}), "BGConfusion")
    end
  end

  test "discard queries ignore Corruption and Swivel but still use Streamline's own cost" do
    alias Spire.PowerChange
    alias Spire.Content.BoardGame.{Cards, Powers}

    cards = [Cards.DefendRed.base(), Cards.StrikeRed.base(), Cards.Streamline.base()]
    catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(discard: Enum.map(cards, & &1.key)))

    rules =
      for power <- [Powers.Corruption, Powers.FreeAttack] do
        PowerChange.new(:apply_power, "p", power.definition(), Quantity.literal(:count, 1))
      end

    {state, _} = Program.run(state, Program.sequence(rules))
    for card <- cards, do: assert(CardEconomy.current_cost(state, "p", card.key, catalog) > 0)
    # Streamline reduces its own cost by the number of physical Powers in play.
    state =
      State.put_zones(state, "p", %{State.zones!(state, "p") | powers: ["power-a", "power-b"]})

    assert CardEconomy.current_cost(state, "p", Cards.Streamline.base().key, catalog) == 0
  end

  test "discard recovery uses current fixed costs and excludes X-cost cards" do
    blank = Program.sequence([])
    free = Card.new("free", Quantity.literal(:energy, 0), :skill, blank)
    variable = Card.new("variable", CardCost.x(), :skill, blank)
    paid = Card.new("paid", Quantity.literal(:energy, 1), :skill, blank)

    unplayable =
      Card.new("unplayable", Quantity.literal(:energy, 0), :curse, blank, playable: false)

    catalog =
      Catalog.new([free, paid, variable, unplayable], %{
        "a" => "free",
        "b" => "paid",
        "c" => "variable",
        "d" => "unplayable",
        "e" => "unplayable"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10)})
      |> State.put_zones("p", Zones.new(discard: ["a", "b", "c", "d"], hand: ["e"]))

    assert CardEconomy.current_cost(state, "p", "d", catalog) == :unplayable

    zero = Quantity.literal(:energy, 0)
    selected = CardMove.new("p", CardRef.relative(:chosen), :discard, :hand)
    top = CardEconomy.on_top_cost("p", zero, selected)
    assert Codec.decode_rule(Codec.encode_rule(top)) == top
    assert {^state, []} = Program.run(state, top, catalog: catalog)

    {next, _} = Program.run(state, CardEconomy.recover_cost("p", zero), catalog: catalog)
    assert State.zones!(next, "p").hand == ["e", "a"]
    assert State.zones!(next, "p").discard == ["b", "c", "d"]

    {recycled, _} = Program.run(next, CardEconomy.recycle("p", "e"), catalog: catalog)
    assert State.actor!(recycled, "p").energy == 0
    assert State.zones!(recycled, "p").exhaust == ["e"]
  end
end
