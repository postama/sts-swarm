defmodule Spire.StatusCardsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    Catalog,
    ChooseOption,
    Choices,
    Codec,
    Combat,
    Die,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards

  @modules [
    Cards.SneckoEyeDrawTwoCards,
    Cards.SneckoEyeGainDazed,
    Cards.Parasite,
    Cards.AscendersBane,
    Cards.Burn,
    Cards.Dazed,
    Cards.Slimed,
    Cards.VoidCard,
    Cards.Duality2Block,
    Cards.Duality2Damage,
    Cards.GremlinHornDrawACard,
    Cards.GremlinHornGainEnergy
  ]
  @fixtures Enum.reduce(
              ["status_cards", "ascenders_bane", "parasite", "snecko_options"],
              %{"cases" => [], "options" => []},
              fn file, acc ->
                data =
                  __DIR__
                  |> Path.join("fixtures/" <> file <> ".json")
                  |> File.read!()
                  |> :json.decode()

                Map.merge(acc, data, fn _key, old, new ->
                  if is_list(old) and is_list(new), do: old ++ new, else: new
                end)
              end
            )

  test "Parasite is an unplayable zero-Energy Curse, never an X-cost card" do
    card = Cards.Parasite.base()
    assert card.cost == Quantity.literal(:energy, 0)
    refute card.playable
    assert Codec.decode_card(Codec.encode_card(card)) == card
  end

  defp catalog do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    definitions = Enum.flat_map(@modules, & &1.definitions()) ++ [idle]
    Catalog.new(definitions, Map.new(definitions, &{&1.key, &1.key}))
  end

  defp state(before) do
    State.new(
      %{
        "p" =>
          Actor.new(:player, 10, 10,
            energy: before["energy"],
            block: before["block"],
            weak: before["weak"],
            vulnerable: before["vulnerable"]
          ),
        "e" => Actor.new(:enemy, 100, 100)
      },
      before["rng_state"]
    )
    |> State.put_zones("p", Zones.new(hand: before["hand"]))
    |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})
  end

  defp snapshot(state, expected) do
    p = State.actor!(state, "p")

    assert {p.hp, p.block, p.energy, p.weak, p.vulnerable} ==
             {expected["hp"], expected["block"], expected["energy"], expected["weak"],
              expected["vulnerable"]}

    z = State.zones!(state, "p")

    for field <- [:hand, :draw, :discard, :exhaust, :supply],
        do: assert(Map.fetch!(z, field) == expected[Atom.to_string(field)])

    assert state.rng.state == expected["rng_state"]
  end

  defp drain_cleanup(combat) do
    if combat.phase == :discard do
      case Combat.legal_actions(combat) do
        [action | _] ->
          {next, _} = Combat.step(combat, action)
          drain_cleanup(next)

        [] ->
          combat
      end
    else
      combat
    end
  end

  test "864 actual card cases cover legality, paid cleanup, chosen Exhaust, draw hooks, and turn end" do
    assert length(@fixtures["cases"]) == 864
    catalog = catalog()

    for example <- @fixtures["cases"] do
      initial = state(example["before"])
      key = example["key"]

      if metadata = example["definition"] do
        definition = Cards.fetch!(key)
        assert definition.purgeable == metadata["purgeable"]
        assert definition.ethereal == metadata["ethereal"]
        assert definition.playable == metadata["playable"]
        assert Atom.to_string(definition.kind) == metadata["kind"]

        # Python uses -1 for Parasite; native Curses expose zero rather than X.
        assert Spire.CardCost.mechanics(definition.cost) ==
                 if(metadata["cost"] == -1 and definition.key != "BGParasite",
                   do: Spire.CardCost.mechanics(Spire.CardCost.x()),
                   else: Quantity.mechanics(Quantity.literal(:energy, max(metadata["cost"], 0)))
                 )
      end

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["playable"]

      if example["playable"] do
        {played, trace} = CardPlay.play(initial, catalog, "p", action)
        snapshot(played, example["played"])

        assert CardPlay.preview(initial, catalog, "p", action) == %{
                 observation: State.observe(played),
                 trace: trace
               }
      end

      {exhausted, _} =
        Program.run(initial, CardMove.new("p", key, :hand, :exhaust), catalog: catalog)

      snapshot(exhausted, example["exhausted"])

      draw_state =
        State.put_zones(initial, "p", Zones.new(hand: ["idle"], draw: [key], known_top: [key]))

      draw = Effect.draw("p", Quantity.literal(:count, 1))
      {drawn, trace} = Program.run(draw_state, draw, catalog: catalog)
      snapshot(drawn, example["drawn"])

      assert Program.preview(draw_state, draw, catalog: catalog) == %{
               observation: State.observe(drawn),
               trace: trace
             }

      combat =
        Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      initial =
        Reactions.register(
          combat.state,
          "enemy-boundary",
          Trigger.new(:enemy_turn_start, Program.sequence([]))
        )

      {ending, _} = Combat.step(%{combat | state: initial}, :end_turn)
      done = drain_cleanup(Codec.decode_combat(Codec.encode_combat(ending)))
      snapshot(done.state, example["cleanup"])
    end

    for module <- @modules, card <- module.definitions() do
      assert Cards.fetch!(card.key) == card
      assert card.upgrade == nil
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end

  test "1440 option bodies preserve fixed damage and Block, capped Energy, and known draws" do
    assert length(@fixtures["options"]) == 1440

    assert Enum.any?(@fixtures["options"], fn ex ->
             Map.has_key?(ex["after"], "python_hand") and
               ex["after"]["python_hand"] != ex["after"]["hand"]
           end)

    for example <- @fixtures["options"] do
      option = Cards.fetch!(example["key"])

      parent =
        Card.new(
          "parent",
          Quantity.literal(:energy, 0),
          :skill,
          ChooseOption.new(Target.relative(:self), [option.body])
        )

      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
      draw = Map.get(example, "draw_before", ["idle"])
      dazes = for n <- 1..10, do: "daze#{n}"

      copies =
        Map.new(draw, &{&1, "idle"})
        |> Map.merge(%{"parent" => "parent", "idle" => "idle"})
        |> Map.merge(Map.new(dazes, &{&1, "BGDazed"}))

      catalog = Catalog.new([parent, idle, Cards.Dazed.base()], copies)

      initial =
        State.new(%{
          "p" =>
            Actor.new(:player, 10, 10,
              energy: example["energy"],
              block: example["block"],
              strength: example["strength"],
              weak: example["weak"]
            ),
          "e" => Actor.new(:enemy, 100, 100, vulnerable: example["vulnerable"])
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["parent"], draw: draw, known_top: Enum.reverse(draw), supply: dazes)
        )

      bonus =
        Power.new("bonus", [], card_block_bonus: Quantity.as(:block, Quantity.power(:stacks)))

      {initial, _} =
        Program.run(
          initial,
          PowerChange.new(
            :apply_power,
            "p",
            bonus,
            Quantity.literal(:count, example["dexterity"])
          )
        )

      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("parent"))
      {next, _} = Choices.resolve(waiting, 0, combat: true)

      next =
        if next.pending_choice, do: elem(Choices.resolve(next, "e", combat: true), 0), else: next

      expected = example["after"]
      p = State.actor!(next, "p")
      e = State.actor!(next, "e")

      assert {p.block, p.energy, p.weak, e.hp, e.vulnerable} ==
               {expected["block"], expected["energy"], expected["weak"], expected["hp"],
                expected["vulnerable"]}

      assert State.zones!(next, "p").hand == expected["hand"]

      assert Enum.map(State.zones!(next, "p").draw, &if(&1 in dazes, do: "BGDazed", else: &1)) ==
               expected["draw"]

      assert length(State.zones!(next, "p").supply) ==
               if(option.key == "BGSneckoEyeGainDazed", do: 9, else: 10)

      assert State.zones!(next, "p").discard == ["parent"]
    end
  end

  test "mandatory Void payment finishes within a reshuffling card before deferred shuffle damage" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "scrawl" => "BGScrawl",
        "void" => "BGVoidCard",
        "idle" => "BGStrike_R"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["scrawl"], discard: ["void", "idle"]))

    power = Spire.Content.BoardGame.Powers.AThousandCuts.definition()

    {initial, _} =
      Program.run(initial, PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 2)))

    {queued, _} = CardPlay.play(initial, catalog, "p", Action.play_card("scrawl"))
    assert State.actor!(queued, "p").energy == 1
    assert State.zones!(queued, "p").supply == ["void"]
    assert State.zones!(queued, "p").hand == ["idle"]
    assert State.zones!(queued, "p").exhaust == ["scrawl"]
    assert State.actor!(queued, "e").hp == 100
    [id] = Reactions.available(queued)
    {waiting, _} = Reactions.resolve(queued, id, catalog: catalog, combat: true)
    {done, _} = Choices.resolve(waiting, "e", combat: true)
    assert State.actor!(done, "e").hp == 98
  end

  test "Burn's fixed damage is absorbed by Block and immediate defeat prevents later cleanup" do
    initial =
      State.new(%{
        "p" => Actor.new(:player, 1, 10, weak: 1, vulnerable: 1),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["BGBurn", "idle"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(initial, catalog(), "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {ending, _} = Combat.step(combat, :end_turn)
    [id] = Reactions.available(ending.state)
    {done, _} = Combat.step(ending, {:reaction, id})
    assert done.phase == :lost
    assert State.zones!(done.state, "p").hand == ["BGBurn", "idle"]
    assert State.zones!(done.state, "p").discard == []
  end

  test "Parasite preserves its source removal penalty without applying it on combat movement" do
    card = Cards.Parasite.base()
    source = Enum.find(@fixtures["cases"], &(&1["key"] == card.key))["definition"]

    assert source["removal_effects"] == [
             %{"type" => "lose_hp", "target" => "self", "amount" => 2}
           ]

    assert card.purgeable

    assert card.on_master_deck_remove ==
             Effect.lose_hp(Target.relative(:self), Quantity.literal(:hp, 2))

    # Standalone typed effect verification; there is no native master deck/removal action.
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: 5),
        "e" => Actor.new(:enemy, 100, 100)
      })

    body = Program.bind_targets(card.on_master_deck_remove, %{self: "p"})
    {hurt, _} = Program.run(state, body)
    assert State.actor!(hurt, "p").hp == 8
    assert State.actor!(hurt, "p").block == 5
  end
end
