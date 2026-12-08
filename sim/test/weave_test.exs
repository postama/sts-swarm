defmodule Spire.WeaveTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    PowerChange,
    Program,
    Quantity,
    Scry,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.{CutThroughFate, ThirdEye, Weave}
  alias Spire.Content.BoardGame.Powers.Conclusion
  @fixtures __DIR__ |> Path.join("fixtures/weave_scry.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp state(zones, enemies \\ 1, hp \\ 100) do
    actors =
      Map.new(0..(enemies - 1), &{"e#{&1}", Actor.new(:enemy, hp, 100)})
      |> Map.put("p", Actor.new(:player, 10, 10, energy: 1))

    State.new(actors, 42) |> State.put_zones("p", zones)
  end

  defp catalog(key, copies) do
    Catalog.new(
      Weave.definitions() ++ ThirdEye.definitions() ++ CutThroughFate.definitions() ++ [idle()],
      Map.merge(
        %{
          "w1" => key,
          "w2" => key,
          "filler" => "idle",
          "held" => "idle",
          "eye" => "BGThirdEye",
          "cut" => "BGCutThroughFate"
        },
        copies
      )
    )
  end

  defp snapshot(state, expected, aliases) do
    rename = fn ids -> Enum.map(ids, &Map.get(aliases, &1, &1)) end
    zones = State.zones!(state, "p")

    assert {zones.hand, zones.draw, zones.discard} ==
             {rename.(expected["hand"]), rename.(expected["draw"]), rename.(expected["discard"])}

    assert zones.scry == []
    assert zones.playing == []

    for {enemy, i} <- Enum.with_index(expected["enemies"]) do
      actor = State.actor!(state, "e#{i}")

      assert {actor.hp, actor.block, actor.vulnerable} ==
               {enemy["hp"], enemy["block"], enemy["vulnerable"]}
    end

    player = State.actor!(state, "p")

    assert {player.energy, player.block, player.weak} ==
             {expected["energy"], expected["block"], expected["weak"]}

    stats = TurnStats.get(state, "p")
    assert {stats.cards_played, stats.attacks_played} == {expected["cards"], expected["attacks"]}
    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "96 ordinary Python Weave plays verify unboosted damage and identity-independent representation" do
    assert Spire.CatalogFixture.verify(Weave, "weave") == 96

    for {card, damage, bonus} <- [{Weave.base(), 1, 5}, {Weave.upgraded(), 2, 6}] do
      assert Cards.fetch!(card.key) == card
      inline = Card.mechanics(card).on_scry_discard
      assert inline.op == :autoplay_card
      assert inline.from == :scry
      assert inline.energy_cost == :free

      assert inline.body.amounts == [
               %{
                 op: :add,
                 unit: :damage,
                 left: %{op: :literal, unit: :damage, value: damage},
                 right: %{op: :literal, unit: :damage, value: bonus}
               }
             ]
    end
  end

  test "96 Python Scry cases compare all 768 selections, separate copies and modifier consumption between plays" do
    for example <- @fixtures["cases"] do
      catalog = catalog(example["key"], %{})

      initial =
        state(Zones.new(hand: ["eye", "held"], draw: ["filler", "w2", "w1"]))
        |> State.put_actor(
          "p",
          Actor.new(:player, 10, 10,
            energy: 1,
            strength: example["strength"],
            weak: example["weak"]
          )
        )
        |> State.put_actor(
          "e0",
          Actor.new(:enemy, 100, 100,
            block: example["enemy_block"],
            vulnerable: example["vulnerable"]
          )
        )
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))

      initial = %{initial | rng: Spire.RNG.new(example["seed"])}
      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("eye"))
      assert Choices.available(waiting) == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        {done, trace} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), result["selected"],
            combat: true
          )

        assert Choices.preview(waiting, result["selected"], combat: true) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        snapshot(done, result["after"], %{"BGThirdEye" => "eye"})
      end
    end
  end

  test "actual Cut Through Fate Scry offers a fresh Weave target before its following draw" do
    for example <- @fixtures["target_cases"] do
      catalog = catalog(example["key"], %{})
      initial = state(Zones.new(hand: ["cut"], draw: ["filler", "w1"]), 2)
      initial = %{initial | rng: Spire.RNG.new(example["seed"])}
      {looking, _} = CardPlay.play(initial, catalog, "p", Action.play_card("cut", "e0"))
      {choosing, _} = Choices.resolve(looking, ["w1"], combat: true)
      assert Choices.available(choosing) == Enum.map(example["targets"], &"e#{&1}")
      assert State.zones!(choosing, "p").hand == []
      assert State.zones!(choosing, "p").scry == ["w1"]
      assert State.zones!(choosing, "p").discard == []

      for result <- example["results"] do
        {done, trace} =
          Choices.resolve(
            Codec.decode_state(Codec.encode_state(choosing)),
            "e#{result["target"]}",
            combat: true
          )

        assert Choices.preview(choosing, "e#{result["target"]}", combat: true) ==
                 %{observation: State.observe(done), trace: trace}

        snapshot(done, result["after"], %{"BGCutThroughFate" => "cut"})
      end
    end
  end

  test "the Scry-only bonus ends before a reshuffle redraw and normal replay of that same physical copy" do
    for {card, boosted, normal} <- [{Weave.base(), 6, 1}, {Weave.upgraded(), 8, 2}] do
      catalog = catalog(card.key, %{})
      initial = state(Zones.new(hand: ["cut"], draw: ["w1"]))
      {looking, _} = CardPlay.play(initial, catalog, "p", Action.play_card("cut", "e0"))
      {drawn, _} = Choices.resolve(looking, ["w1"], combat: true)
      assert State.zones!(drawn, "p").hand == ["w1"]
      assert State.zones!(drawn, "p").discard == ["cut"]
      assert State.actor!(drawn, "e0").hp == 99 - boosted
      {again, _} = CardPlay.play(drawn, catalog, "p", Action.play_card("w1", "e0"))
      assert State.actor!(again, "e0").hp == 99 - boosted - normal
      assert TurnStats.get(again, "p").attacks_played == 3
      assert State.actor!(again, "p").energy == 0
    end
  end

  test "after the first Weave kills one enemy the second targets the sole survivor using fresh Weak state" do
    catalog = catalog("BGWeave", %{})

    initial =
      state(Zones.new(hand: ["eye"], draw: ["w2", "w1"]), 2)
      |> State.put_actor("p", Actor.new(:player, 10, 10, energy: 1, weak: 1))
      |> State.put_actor("e0", Actor.new(:enemy, 1, 100))

    {looking, _} = CardPlay.play(initial, catalog, "p", Action.play_card("eye"))
    {choosing, _} = Choices.resolve(looking, ["w1", "w2"], combat: true)
    {done, _} = Choices.resolve(choosing, "e0", combat: true)
    assert State.actor!(done, "e0").hp == 0
    assert State.actor!(done, "e1").hp == 94
    assert State.actor!(done, "p").weak == 0
    assert State.zones!(done, "p").discard == ["w1", "w2", "eye"]
    assert done.pending_choice == nil
    assert TurnStats.get(done, "p").attacks_played == 2
  end

  test "Conclusion suppresses replacement play; victory discards future selected copies without playing them" do
    catalog = catalog("BGWeave", %{})
    initial = state(Zones.new(draw: ["w2", "w1"]))

    {blocked, _} =
      Program.run(
        initial,
        PowerChange.new(:apply_power, "p", Conclusion.definition(), Quantity.literal(:count, 1))
      )

    {looking, _} =
      Program.run(blocked, Scry.new("p", Quantity.literal(:count, 2)), catalog: catalog)

    {done, _} = Choices.resolve(looking, ["w1", "w2"], combat: true)
    assert State.actor!(done, "e0").hp == 100
    assert State.zones!(done, "p").discard == ["w1", "w2"]
    assert TurnStats.get(done, "p").cards_played == 0
    lethal = state(Zones.new(hand: ["eye"], draw: ["w2", "w1"]), 1, 1)
    {looking, _} = CardPlay.play(lethal, catalog, "p", Action.play_card("eye"))
    {won, _} = Choices.resolve(looking, ["w1", "w2"], combat: true)
    assert State.outcome(won) == :won
    assert State.zones!(won, "p").discard == ["w1", "w2", "eye"]
    assert State.zones!(won, "p").scry == []
    assert TurnStats.get(won, "p").attacks_played == 1
  end
end
