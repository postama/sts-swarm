defmodule Spire.HistoryCopyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardCost,
    CardHistory,
    CardPlay,
    CardRef,
    Catalog,
    ChooseEnemy,
    Choices,
    Codec,
    CombatStats,
    Condition,
    Effect,
    HistoryCopy,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  @costs __DIR__ |> Path.join("fixtures/history_costs.json") |> File.read!() |> :json.decode()

  defp initial do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: 6),
      "q" => Actor.new(:player, 10, 10),
      "e" => Actor.new(:enemy, 100, 100)
    })
    |> State.put_zones("p", Zones.new())
    |> State.put_zones("q", Zones.new())
  end

  test "108 source copy transitions also resolve through historical definitions" do
    assert Spire.CardCopyFixture.verify("card_copies", history: true) == 108
  end

  test "64 actual corrected source transitions match current HP-cost rules and retain raw printed-cost differences" do
    assert length(@costs["cases"]) == 64
    assert Enum.any?(@costs["cases"], &(&1["python_after"] != &1["after"]))

    for ex <- @costs["cases"] do
      card = Cards.fetch!(ex["key"])
      catalog = Catalog.new([card], %{card.key => card.key})

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 3, strength: 2, weak: 1),
            "e" => Actor.new(:enemy, 100, 100, block: 3, vulnerable: 1)
          },
          ex["seed"]
        )
        |> State.put_zones("p", Zones.new(discard: [card.key]))
        |> CardHistory.record("p", card.key, card)

      state = %{
        state
        | combat_stats: %{"p" => %CombatStats{hp_lost: if(ex["hurt"], do: 1, else: 0)}}
      }

      assert CardHistory.current_cost(state, "p", hd(state.card_history), catalog) ==
               ex["current_cost"]

      rule = HistoryCopy.new("p", Quantity.literal(:energy, ex["cost"]))
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
      {done, trace} = Program.run(state, rule, catalog: catalog, combat: true)
      expected = ex["after"]
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable, State.actor!(done, "p").weak,
              State.actor!(done, "p").energy} ==
               {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
                expected["energy"]}

      assert State.zones!(done, "p").discard == expected["discard"]
      assert Spire.TurnStats.get(done, "p").cards_played == expected["cards_played"]
      assert Spire.TurnStats.get(done, "p").attacks_played == expected["attacks_played"]
      assert done.rng.state == expected["rng_state"]

      assert Program.preview(state, rule, catalog: catalog, combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "other players' Blood for Blood uses the copying player's cost history" do
    card = Cards.BloodForBlood.base()
    catalog = Catalog.new([card], %{"past" => card.key})

    state =
      initial()
      |> State.put_zones("q", Zones.new(discard: ["past"]))
      |> CardHistory.record("q", "past", card)

    state = %{state | combat_stats: %{"q" => %CombatStats{hp_lost: 1}}}
    assert CardHistory.last_match(state, "p", 3).owner == "q"
    assert CardHistory.last_match(state, "p", 1) == nil
    state = %{state | combat_stats: %{"p" => %CombatStats{hp_lost: 1}}}
    assert CardHistory.last_match(state, "p", 1).owner == "q"

    {done, _} =
      Program.run(state, HistoryCopy.new("p", Quantity.literal(:energy, 1)), catalog: catalog)

    assert State.actor!(done, "e").hp == 96
    assert State.zones!(done, "q").discard == ["past"]
    assert State.zones!(done, "p").discard == []
    assert List.last(done.card_history).owner == "p"
  end

  test "nonphysical history sources can suspend and resume a copy without inventing an owned original" do
    own = Target.relative(:self)

    card =
      Card.new(
        "virtual",
        Quantity.literal(:energy, 0),
        :skill,
        ChooseEnemy.new(own, :enemy, Effect.gain_block(own, Quantity.literal(:block, 2))),
        copyable: false,
        copyable_by_history: true
      )

    state = CardHistory.record(initial(), "q", nil, card)
    catalog = Catalog.new([], %{})
    rule = HistoryCopy.new("p", Quantity.literal(:energy, 0))
    {waiting, _} = Program.run(state, rule, catalog: catalog)
    [copy] = Map.keys(waiting.card_copies)
    assert waiting.card_copies[copy] == %{owner: "p", source: nil, history: 1}
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e")
    assert State.actor!(done, "p").block == 2
    assert done.card_copies == %{}
    assert State.zones!(done, "p").playing == []
  end

  test "chosen-X legality and Burst copies use the same inherited X for history conditions" do
    own = Target.relative(:self)
    x = Quantity.played_card(:x_energy)
    past = Cards.StrikeWatcher.base()
    # This probe's two-Energy cost makes the history match independent of the original's payment.
    past = %{
      past
      | cost: Quantity.literal(:energy, 2),
        printed_cost: Quantity.literal(:energy, 2)
    }

    matcher =
      Card.new("matcher", CardCost.x(), :skill, HistoryCopy.new(own, x),
        play_condition: Condition.history_match(own, x)
      )

    catalog = Catalog.new([past, matcher], %{"past" => past.key, "matcher" => matcher.key})

    state =
      initial()
      |> State.put_zones("p", Zones.new(hand: ["matcher"], discard: ["past"]))
      |> CardHistory.record("p", "past", past)

    assert CardPlay.legal_actions(state, catalog, "p") == [Action.play_card("matcher", nil, 2)]

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "p", Powers.Burst.definition(), Quantity.literal(:count, 1))
      )

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("matcher", nil, 2))
    assert State.actor!(done, "e").hp == 98
    assert State.actor!(done, "p").energy == 4
    assert Spire.TurnStats.get(done, "p").cards_played == 4
    assert done.card_copies == %{}
    assert done.card_play_snapshots == %{}
  end

  test "the latest eligible definition wins across owners; Powers and copies do not shadow it" do
    body =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 3)
      ])

    a = Card.new("older", Quantity.literal(:energy, 1), :skill, Program.sequence([]))

    b =
      Card.new("latest", Quantity.literal(:energy, 1), :attack, body,
        target: :enemy,
        replayable: false
      )

    c = Card.new("power", Quantity.literal(:energy, 1), :power, Program.sequence([]))

    d =
      Card.new("excluded", Quantity.literal(:energy, 1), :skill, Program.sequence([]),
        copyable: false
      )

    state =
      initial()
      |> CardHistory.record("p", nil, a)
      |> CardHistory.record("q", nil, b)
      |> CardHistory.record("p", nil, c)
      |> CardHistory.record("q", nil, d)

    assert CardHistory.last_match(state, "p", 1).id == 2

    {done, _} =
      Program.run(state, HistoryCopy.new("p", Quantity.literal(:energy, 1)),
        catalog: Catalog.new([], %{})
      )

    assert State.actor!(done, "e").hp == 97
    assert CardHistory.last_match(done, "p", 1).id == 2
    refute List.last(done.card_history).card.copyable
  end

  test "cost modifiers apply in the copying player context and legality projects the current card's consumed waiver" do
    own = Target.relative(:self)
    x = Quantity.played_card(:x_energy)
    body = Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)])
    past = Card.new("past", Quantity.literal(:energy, 2), :attack, body, target: :enemy)

    matcher =
      Card.new("matcher", CardCost.x(), :skill, HistoryCopy.new(own, x),
        play_condition: Condition.history_match(own, x, CardRef.relative(:source))
      )

    catalog = Catalog.new([past, matcher], %{"past" => past.key, "matcher" => matcher.key})

    base =
      initial()
      |> State.put_zones("p", Zones.new(hand: ["matcher"], discard: ["past"]))
      |> CardHistory.record("p", "past", past)

    {attack_free, _} =
      PowerChange.resolve(
        base,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.FreeAttack.definition(),
          Quantity.literal(:count, 1)
        )
      )

    assert CardPlay.legal_actions(attack_free, catalog, "p") == [
             Action.play_card("matcher", nil, 0)
           ]

    {done, _} = CardPlay.play(attack_free, catalog, "p", Action.play_card("matcher", nil, 0))
    assert State.actor!(done, "e").hp == 99
    assert State.actor!(done, "p").energy == 6
    assert done.powers == %{}

    {card_free, _} =
      PowerChange.resolve(
        base,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.FreeCard.definition(),
          Quantity.literal(:count, 1)
        )
      )

    assert CardPlay.legal_actions(card_free, catalog, "p") == []
    assert card_free.powers["p"]["BGFreeCardPower"].stacks == 1
  end

  test "X costs stay symbolic, while an explicit historical instance can inherit its recorded X" do
    own = Target.relative(:self)
    x = Quantity.played_card(:x_energy)

    past =
      Card.new(
        "past-x",
        CardCost.x(),
        :skill,
        Effect.gain_card_block(own, Quantity.as(:block, x))
      )

    matcher =
      Card.new("matcher", CardCost.x(), :skill, HistoryCopy.new(own, x),
        play_condition: Condition.history_match(own, x, CardRef.relative(:source))
      )

    catalog = Catalog.new([past, matcher], %{"past" => past.key, "matcher" => matcher.key})

    base =
      initial()
      |> State.put_zones("p", Zones.new(hand: ["matcher"], discard: ["past"]))
      |> CardHistory.record("p", "past", past, 3)

    assert CardHistory.last_match(base, "p", 0) == nil
    assert CardHistory.last_match(base, "p", 3) == nil

    {free, _} =
      PowerChange.resolve(
        base,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Corruption.definition(),
          Quantity.literal(:count, 1)
        )
      )

    assert CardPlay.legal_actions(free, catalog, "p") == []
    assert CardHistory.last_match(free, "p", 0) == nil

    {done, _} =
      Program.run(
        Codec.decode_state(Codec.encode_state(free)),
        Spire.CardCopy.history("p", 1, x_energy: Quantity.literal(:energy, 3)),
        catalog: catalog
      )

    assert State.actor!(done, "p").block == 3
    assert State.actor!(done, "p").energy == 6
    assert Enum.at(done.card_history, 1).x_energy == 3
    assert State.zones!(done, "p").exhaust == []
    assert State.zones!(done, "p").hand == ["matcher"]
  end

  test "nested Scry autoplay remains the most recent zero-cost play, after worker exchange" do
    catalog =
      Catalog.new(Cards.JustLucky.definitions() ++ Cards.Weave.definitions(), %{
        "lucky" => "BGJustLucky",
        "weave" => "BGWeave"
      })

    state = initial() |> State.put_zones("p", Zones.new(hand: ["lucky"], draw: ["weave"]))
    state = %{state | die: %Spire.Die{initial: 1, face: 1, locked: true}}
    {looking, _} = CardPlay.play(state, catalog, "p", Action.play_card("lucky", "e"))
    assert Enum.map(looking.card_history, & &1.source) == ["lucky"]

    {done, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(looking)), ["weave"], combat: true)

    assert Enum.map(done.card_history, & &1.source) == ["lucky", "weave"]
    assert CardHistory.last_match(done, "p", 0, catalog).source == "weave"

    {copied, _} =
      Program.run(done, HistoryCopy.new("p", Quantity.literal(:energy, 0)),
        catalog: catalog,
        combat: true
      )

    assert State.actor!(copied, "e").hp == 92
    assert copied.card_play_snapshots == %{}
    assert Codec.decode_state(Codec.encode_state(copied)) == copied
  end
end
