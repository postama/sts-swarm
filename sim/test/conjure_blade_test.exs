defmodule Spire.ConjureBladeTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Autoplay, CardPlay, Catalog, Codec, Program, State, Zones}
  alias Spire.Content.BoardGame.{Cards, Powers}

  @fixtures __DIR__
            |> Path.join("fixtures/conjure_blade_card.json")
            |> File.read!()
            |> :json.decode()

  test "actual legal chosen-X plays verify zero through six Energy, payment and physical persistence" do
    assert length(@fixtures["cases"]) == 16
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["outcomes"]))) == 56

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(Cards.ConjureBlade.definitions(), %{key => key})

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [key]))

      actions = CardPlay.legal_actions(initial, catalog, "p")
      assert Enum.map(actions, & &1.x_energy) == Enum.map(example["outcomes"], & &1["x_energy"])

      for expected <- example["outcomes"] do
        action = Action.play_card(key, nil, expected["x_energy"])
        {done, trace} = CardPlay.play(initial, catalog, "p", action)
        assert State.actor!(done, "p").energy == expected["energy"]
        assert State.zones!(done, "p").powers == expected["powers"]
        assert State.zones!(done, "p").hand == expected["hand"]
        assert State.zones!(done, "p").discard == expected["discard"]
        assert State.zones!(done, "p").exhaust == expected["exhaust"]

        assert Map.new(done.powers["p"], fn {k, entry} -> {k, entry.stacks} end) ==
                 expected["power_stacks"]

        assert done.rng.state == expected["rng_state"]

        assert CardPlay.preview(initial, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        assert Codec.decode_state(Codec.encode_state(done)) == done
      end
    end

    for card <- Cards.ConjureBlade.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end

    assert Powers.fetch!("BGConjureBladePower") == Powers.ConjureBlade.definition()

    assert Spire.ScopedCardBonusFixture.verify(
             Powers.ConjureBlade.definition(),
             "conjure_blade_power"
           ) == 640
  end

  test "physical copies add X+1 and X+2, coexist with Apotheosis, and leave Defend's bonus unchanged" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "a" => "BGConjureBlade",
        "b" => "BGConjureBlade+",
        "apoth" => "BGApotheosis+",
        "strike" => Cards.StrikeWatcher.base().key,
        "defend" => Cards.DefendWatcher.base().key
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["a", "b", "apoth", "strike", "defend"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("a", nil, 1))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("b", nil, 1))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("apoth"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("defend"))
    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("strike", "e"))
    assert done.powers["p"]["BGConjureBladePower"].stacks == 5
    assert State.actor!(done, "e").hp == 93
    assert State.actor!(done, "p").block == 2
    assert State.actor!(done, "p").energy == 1
    assert State.zones!(done, "p").powers == ["a", "b", "apoth"]
  end

  test "free physical autoplay uses zero X while preserving the printed upgrade bonus" do
    for card <- Cards.ConjureBlade.definitions() do
      catalog = Catalog.new(Cards.ConjureBlade.definitions(), %{"c" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      {done, _} =
        Program.run(state, Autoplay.new("p", "c", :hand), catalog: catalog, combat: true)

      assert done.powers["p"]["BGConjureBladePower"].stacks ==
               if(card.key == "BGConjureBlade+", do: 2, else: 1)

      assert State.actor!(done, "p").energy == 6
      assert State.zones!(done, "p").powers == ["c"]
    end
  end
end
