defmodule Spire.DazeCardsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardHistory,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    EnemyLayout,
    Power,
    PowerChange,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  @modules [Cards.WildStrike, Cards.PowerThrough, Cards.Immolate]
  @fixtures __DIR__ |> Path.join("fixtures/daze_cards.json") |> File.read!() |> :json.decode()
  @plain %{
    "hp" => 40,
    "block" => 0,
    "dexterity" => 0,
    "strength" => 0,
    "weak" => 0,
    "vulnerable" => 0,
    "enemy_block" => 0
  }

  defp initial(card, before, extra \\ %{}) do
    definitions = Enum.flat_map(@modules, & &1.definitions()) ++ Cards.Dazed.definitions()
    filler = Card.new("filler", Quantity.literal(:energy, 0), :skill, Spire.Program.sequence([]))
    supply = for n <- 1..10, do: "daze#{n}"

    copies =
      Map.new(supply, &{&1, "BGDazed"})
      |> Map.merge(%{
        card.key => card.key,
        "held" => "filler",
        "old" => "filler",
        "old-discard" => "filler"
      })

    catalog = Catalog.new(definitions ++ [filler], copies)

    actors =
      %{
        "p" =>
          Actor.new(:player, 10, 10,
            energy: 3,
            block: before["block"],
            strength: before["strength"],
            weak: before["weak"]
          ),
        "e" =>
          Actor.new(:enemy, before["hp"], 40,
            block: before["enemy_block"],
            vulnerable: before["vulnerable"]
          )
      }
      |> Map.merge(extra)

    state =
      State.new(actors)
      |> State.put_zones(
        "p",
        Zones.new(
          hand: [card.key, "held"],
          draw: ["old"],
          discard: ["old-discard"],
          supply: supply
        )
      )

    state =
      Enum.reduce(extra, state, fn {id, actor}, current ->
        if actor.role == :player, do: State.put_zones(current, id, Zones.new()), else: current
      end)

    state =
      if before["dexterity"] == 0, do: state, else: apply_bonus(state, "p", before["dexterity"])

    {state, catalog}
  end

  defp apply_bonus(state, owner, stacks) do
    power =
      Power.new("card-block-bonus", [],
        card_block_bonus: Quantity.as(:block, Quantity.power(:stacks))
      )

    {next, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, owner, power, Quantity.literal(:count, stacks))
      )

    next
  end

  defp labels(ids),
    do: Enum.map(ids, fn id -> if String.starts_with?(id, "daze"), do: "BGDazed", else: id end)

  test "288 actual named plays compare effects, physical acquisition, terminal correction and both upgrades" do
    assert length(@fixtures["cases"]) == 288
    assert Enum.any?(@fixtures["cases"], &(&1["after"]["python_draw"] != &1["after"]["draw"]))

    for ex <- @fixtures["cases"] do
      card = Cards.fetch!(ex["key"])
      {state, catalog} = initial(card, ex["before"])
      state = %{state | rng: Spire.RNG.new(ex["seed"])}
      action = Action.play_card(card.key, if(card.target == :enemy, do: "e", else: nil))
      {waiting, trace} = CardPlay.play(state, catalog, "p", action)
      assert CardPlay.preview(state, catalog, "p", action) == Choices.result(waiting, trace)
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting

      done =
        if waiting.pending_choice do
          target =
            if match?(%Spire.ChoosePlayer{}, waiting.pending_choice.spec), do: "p", else: "e"

          {finished, choice_trace} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target, combat: true)

          assert Choices.preview(waiting, target, combat: true) == %{
                   observation: State.observe(finished),
                   trace: choice_trace
                 }

          finished
        else
          waiting
        end

      expected = ex["after"]
      player = State.actor!(done, "p")
      enemy = State.actor!(done, "e")

      assert {player.energy, player.block, player.weak, enemy.hp, enemy.block, enemy.vulnerable} ==
               {expected["energy"], expected["block"], expected["weak"], expected["hp"],
                expected["enemy_block"], expected["vulnerable"]}

      zones = State.zones!(done, "p")
      assert labels(zones.draw) == expected["draw"]
      assert zones.hand == expected["hand"]
      assert zones.discard == expected["discard"]
      assert zones.exhaust == expected["exhaust"]
      assert length(zones.supply) == 10 - Enum.count(expected["draw"], &(&1 == "BGDazed"))
      assert TurnStats.get(done, "p").cards_played == expected["cards"]
      assert TurnStats.get(done, "p").attacks_played == expected["attacks"]
      assert done.rng.state == expected["rng_state"]
      assert done.card_instances == %{}
      assert [%{owner: "p", card: ^card}] = done.card_history
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for module <- @modules, card <- module.definitions() do
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end

    assert Enum.all?(Cards.WildStrike.definitions(), & &1.contains_strike)
  end

  test "Power Through gives Block to the chosen player while Daze and payment belong to its caster" do
    card = Cards.PowerThrough.base()

    {state, catalog} =
      initial(card, %{@plain | "dexterity" => 2}, %{"q" => Actor.new(:player, 10, 10)})

    state = apply_bonus(state, "q", 4)
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card(card.key))
    assert Choices.available(waiting) == ["p", "q"]
    assert State.zones!(waiting, "p").supply |> length() == 10

    {done, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "q", combat: true)

    assert State.actor!(done, "q").block == 5
    assert State.actor!(done, "p").block == 0
    assert State.actor!(done, "p").energy == 2
    assert State.zones!(done, "q").draw == []
    assert labels(State.zones!(done, "p").draw) == ["old", "BGDazed"]
  end

  test "Immolate hits the selected row and Boss once, then gains two distinct Dazes" do
    card = Cards.Immolate.base()

    {state, catalog} =
      initial(card, @plain, Map.new(["a", "b", "c"], &{&1, Actor.new(:enemy, 40, 40)}))

    state =
      state
      |> EnemyLayout.put_row("b", 1)
      |> EnemyLayout.put_row("c", 2)
      |> EnemyLayout.put_boss("c")

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card(card.key))
    assert Choices.available(waiting) == ["a", "b", "c"]
    {done, _} = Choices.resolve(waiting, "a", combat: true)
    for id <- ["a", "e", "c"], do: assert(State.actor!(done, id).hp == 35)
    assert State.actor!(done, "b").hp == 40
    assert labels(State.zones!(done, "p").draw) == ["old", "BGDazed", "BGDazed"]
    assert length(Enum.uniq(State.zones!(done, "p").draw)) == 3
  end

  test "a Double Tap copy and original each acquire a physical Daze" do
    card = Cards.WildStrike.base()
    {state, catalog} = initial(card, @plain)

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.DoubleAttack.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card(card.key, "e"))
    assert State.actor!(done, "e").hp == 34
    assert labels(State.zones!(done, "p").draw) == ["old", "BGDazed", "BGDazed"]
    assert length(State.zones!(done, "p").supply) == 8
    assert CardHistory.last_match(done, "p", 1, catalog).source == card.key
    assert done.card_copies == %{}
  end

  test "both variants remain playable and finish their other effects with zero or one Daze available" do
    cases = [
      {Cards.WildStrike.base(), 1, 3, 0, 1},
      {Cards.WildStrike.upgraded(), 1, 4, 0, 1},
      {Cards.PowerThrough.base(), 1, 0, 3, 1},
      {Cards.PowerThrough.upgraded(), 1, 0, 4, 1},
      {Cards.Immolate.base(), 2, 5, 0, 2},
      {Cards.Immolate.upgraded(), 2, 7, 0, 2}
    ]

    for {card, cost, damage, block, requested} <- cases, available <- [0, 1] do
      {state, catalog} = initial(card, @plain, %{"q" => Actor.new(:player, 10, 10)})
      zones = State.zones!(state, "p")
      {supply, in_use} = Enum.split(zones.supply, available)

      state =
        state
        |> State.put_zones("p", %{zones | supply: supply})
        |> State.put_zones("q", Zones.new(discard: in_use))

      action = Action.play_card(card.key, if(card.target == :enemy, do: "e", else: nil))
      assert action in CardPlay.legal_actions(state, catalog, "p")
      {waiting, trace} = CardPlay.play(state, catalog, "p", action)
      assert CardPlay.preview(state, catalog, "p", action) == Choices.result(waiting, trace)

      done =
        if waiting.pending_choice do
          target =
            if match?(%Spire.ChoosePlayer{}, waiting.pending_choice.spec), do: "p", else: "e"

          {result, _} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target, combat: true)

          result
        else
          waiting
        end

      gained = min(available, requested)
      assert State.actor!(done, "p").energy == 3 - cost
      assert State.actor!(done, "p").block == block
      assert State.actor!(done, "e").hp == 40 - damage
      assert labels(State.zones!(done, "p").draw) == ["old"] ++ List.duplicate("BGDazed", gained)
      assert State.zones!(done, "p").discard == ["old-discard", card.key]
      assert State.zones!(done, "q").discard == in_use
      assert done.card_instances == %{}
      assert done.rng == state.rng
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "a replay consumes the last available Daze and the original still hits and finishes" do
    card = Cards.WildStrike.base()
    {state, catalog} = initial(card, @plain, %{"q" => Actor.new(:player, 10, 10)})
    zones = State.zones!(state, "p")
    [last | in_use] = zones.supply

    state =
      state
      |> State.put_zones("p", %{zones | supply: [last]})
      |> State.put_zones("q", Zones.new(discard: in_use))

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.DoubleAttack.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card(card.key, "e"))
    assert State.actor!(done, "e").hp == 34
    assert labels(State.zones!(done, "p").draw) == ["old", "BGDazed"]
    assert State.zones!(done, "p").supply == []
    assert State.zones!(done, "p").discard == ["old-discard", card.key]
    gains = Enum.filter(trace, &(&1.op == :card_supply_gained))
    assert Enum.map(gains, & &1.count.value) == [1, 0]
    assert Enum.map(gains, & &1.shortfall.value) == [0, 1]
    assert done.card_copies == %{}
  end
end
