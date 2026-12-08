defmodule Spire.PoisonedStabTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Event,
    Poison,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.PoisonedStab
  alias Spire.Content.BoardGame.Powers.DarkEmbrace
  @fixtures __DIR__ |> Path.join("fixtures/poisoned_stab.json") |> File.read!() |> :json.decode()
  defp apply_poison(id, n), do: Effect.apply_poison(id, Quantity.literal(:poison, n))

  defp snapshot(state, expected) do
    player = State.actor!(state, "p")
    enemy = State.actor!(state, "e")

    assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy,
            Poison.count(state, "e")} ==
             {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
              expected["energy"], expected["poison"]}

    assert TurnStats.get(state, "p").cards_played == expected["cards"]
    assert TurnStats.get(state, "p").attacks_played == expected["attacks"]
    zones = State.zones!(state, "p")

    assert {zones.hand, zones.discard, zones.exhaust} ==
             {expected["hand"], expected["discard"], expected["exhaust"]}

    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "192 Python plays compare ordinary hit modifiers, token limits, Exhaust and later Poison" do
    assert length(@fixtures["cases"]) == 192

    for example <- @fixtures["cases"] do
      card = Cards.fetch!(example["key"])
      catalog = Catalog.new(PoisonedStab.definitions(), %{card.key => card.key})

      state =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: 1,
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [card.key]))

      {state, _} = Program.run(state, apply_poison("e", example["poison"]))
      action = Action.play_card(card.key, "e")
      {done, trace} = CardPlay.play(state, catalog, "p", action)

      assert CardPlay.preview(state, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Enum.find_index(trace, &(&1.op == :hit)) <
               Enum.find_index(trace, &(&1.op == :apply_poison))

      snapshot(done, example["after_play"])
      queued = Reactions.record(done, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
      [id] = Reactions.available(queued)
      {after_proc, trace} = Reactions.resolve(queued, id)

      assert Reactions.preview(queued, id) == %{
               observation: State.observe(after_proc),
               trace: trace
             }

      snapshot(after_proc, example["after_proc"])
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end

    assert Card.upgraded(PoisonedStab.base()) == PoisonedStab.upgraded()
  end

  test "Dark Embrace draws after Poison application and Exhaust cleanup" do
    probe =
      Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        intrinsic: [
          Trigger.new(
            :card_drawn,
            Effect.gain_block("p", Quantity.as(:block, Quantity.resource("e", :poison)))
          )
        ]
      )

    catalog =
      Catalog.new(PoisonedStab.definitions() ++ [probe], %{
        "copy" => "BGPoisonedStab+",
        "probe" => "probe"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["copy"], draw: ["probe"], known_top: ["probe"]))

    {state, _} =
      Program.run(
        state,
        PowerChange.new(:apply_power, "p", DarkEmbrace.definition(), Quantity.literal(:count, 1))
      )

    {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
    assert State.zones!(queued, "p").exhaust == ["copy"]
    assert Poison.count(queued, "e") == 2
    [id] = Reactions.available(queued)
    {drawn, _} = Reactions.resolve(queued, id)
    [probe_id] = Reactions.available(drawn)
    {done, trace} = Reactions.resolve(drawn, probe_id)
    assert Reactions.preview(drawn, probe_id) == %{observation: State.observe(done), trace: trace}
    assert State.actor!(done, "p").block == 2
    assert State.actor!(done, "e").hp == 9
    assert State.zones!(done, "p").hand == ["probe"]
  end

  test "a lethal hit clears old Poison and never adds tokens back to a defeated target" do
    for card <- PoisonedStab.definitions(), other <- [false, true] do
      catalog = Catalog.new(PoisonedStab.definitions(), %{"copy" => card.key})
      actors = %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 1, 1)}
      actors = if other, do: Map.put(actors, "other", Actor.new(:enemy, 10, 10)), else: actors
      state = State.new(actors) |> State.put_zones("p", Zones.new(hand: ["copy"]))
      {state, _} = Program.run(state, apply_poison("e", 3))
      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert Poison.count(done, "e") == 0
      assert Enum.find(trace, &(&1.op == :hit)).tokens_cleared.poison == 3

      if other do
        assert Enum.find(trace, &(&1.op == :apply_poison)).ignored_defeated_target
      else
        refute Enum.any?(trace, &(&1.op == :apply_poison))
      end

      assert State.zones!(done, "p").exhaust == ["copy"]
      assert TurnStats.get(done, "p").attacks_played == 1
      assert TurnStats.get(done, "p").cards_played == 1
    end
  end

  test "both variants require one Energy" do
    for card <- PoisonedStab.definitions() do
      catalog = Catalog.new(PoisonedStab.definitions(), %{"copy" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      refute Action.play_card("copy", "e") in CardPlay.legal_actions(state, catalog, "p")

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      end
    end
  end
end
