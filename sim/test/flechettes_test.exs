defmodule Spire.FlechettesTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardFilter,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Flechettes
  @fixtures __DIR__ |> Path.join("fixtures/flechettes.json") |> File.read!() |> :json.decode()
  defp idle(key, kind),
    do: Card.new(key, Quantity.literal(:energy, 0), kind, Program.sequence([]))

  test "384 actual Python plays verify Skill counts, upgraded extra hit and attack-wide status cleanup" do
    assert length(@fixtures["cases"]) == 384

    for example <- @fixtures["cases"] do
      held =
        Enum.map(example["held"], fn entry ->
          idle(
            entry["copy"],
            Enum.find(CardFilter.kinds(), &(Atom.to_string(&1) == entry["kind"]))
          )
        end)

      catalog =
        Catalog.new(
          Flechettes.definitions() ++ held,
          Map.new(held, &{&1.key, &1.key}) |> Map.put(example["key"], example["key"])
        )

      initial =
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
        |> State.put_zones("p", Zones.new(hand: [example["key"] | Enum.map(held, & &1.key)]))

      action = Action.play_card(example["key"], "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} == {
               example["after"]["hp"],
               example["after"]["block"],
               example["after"]["vulnerable"]
             }

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert State.zones!(done, "p").exhaust == []
      assert done.rng.state == example["after"]["rng_state"]
      count = example["skills"] + if(example["key"] == "BGFlechettes+", do: 1, else: 0)
      assert Enum.count(trace, &(&1.op == :hit)) == count
      assert TurnStats.get(done, "p").hits_dealt == count
      assert TurnStats.get(done, "p").attacks_played == 1

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- Flechettes.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "playing Impatience with an Attack in hand draws nothing and removes one counted Skill" do
    for card <- Flechettes.definitions() do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle("skill", :skill)], %{
          "copy" => card.key,
          "impatience" => "BGImpatience",
          "held" => "skill",
          "hidden" => "skill"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, strength: 2, weak: 1),
          "e" => Actor.new(:enemy, 40, 40, block: 2, vulnerable: 2)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy", "impatience", "held"], draw: ["hidden"]))

      {ready, _} = CardPlay.play(state, catalog, "p", Action.play_card("impatience"))
      assert ready.rng == state.rng
      assert State.zones!(ready, "p").hand == ["copy", "held"]
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("copy", "e"))
      hits = Enum.filter(trace, &(&1.op == :hit))
      count = if card.key == "BGFlechettes+", do: 2, else: 1
      assert length(hits) == count
      assert Enum.map(hits, & &1.amount) == List.duplicate(3, count)
      assert State.actor!(done, "e").hp == 42 - 3 * count
      assert State.actor!(done, "e").vulnerable == 1
      assert State.actor!(done, "p").weak == 0
      assert State.zones!(done, "p").discard == ["impatience", "copy"]
    end
  end

  test "a lethal first hit stops the group without retargeting another enemy" do
    for card <- Flechettes.definitions() do
      catalog =
        Catalog.new(Flechettes.definitions() ++ [idle("skill", :skill)], %{
          "copy" => card.key,
          "a" => "skill",
          "b" => "skill",
          "c" => "skill"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, weak: 1),
          "e" => Actor.new(:enemy, 1, 40, strength: 2, weak: 1, vulnerable: 2),
          "other" => Actor.new(:enemy, 40, 40, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy", "a", "b", "c"]))

      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert State.outcome(done) == :ongoing
      assert Enum.count(trace, &(&1.op == :hit)) == 1
      assert TurnStats.get(done, "p").hits_dealt == 1
      assert State.actor!(done, "e").hp == 0
      assert State.actor!(done, "e").vulnerable == 0
      assert State.actor!(done, "p").weak == 0
      assert State.actor!(done, "other") == State.actor!(state, "other")
      assert State.zones!(done, "p").hand == ["a", "b", "c"]
      assert State.zones!(done, "p").discard == ["copy"]
    end
  end
end
