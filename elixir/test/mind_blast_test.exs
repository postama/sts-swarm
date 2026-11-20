defmodule Spire.MindBlastTest do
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
  alias Spire.Content.BoardGame.Cards.MindBlast
  @fixtures __DIR__ |> Path.join("fixtures/mind_blast.json") |> File.read!() |> :json.decode()
  defp idle(key, kind),
    do: Card.new(key, Quantity.literal(:energy, 0), kind, Program.sequence([]))

  test "256 Python plays compare mixed hand magnitudes, modified damage, zero damage and cleanup" do
    assert length(@fixtures["cases"]) == 256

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
          MindBlast.definitions() ++ held ++ [idle("hidden", :skill)],
          Map.new(held, &{&1.key, &1.key})
          |> Map.put("hidden", "hidden")
          |> Map.put(example["key"], example["key"])
        )

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: 2,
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
        |> State.put_zones(
          "p",
          Zones.new(hand: [example["key"] | Enum.map(held, & &1.key)], draw: ["hidden"])
        )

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
      assert State.zones!(done, "p").draw == example["after"]["draw"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert State.zones!(done, "p").exhaust == []
      assert done.rng.state == example["after"]["rng_state"]
      [hit] = Enum.filter(trace, &(&1.op == :hit))

      assert hit.base_amount ==
               length(held) + if(example["key"] == "BGMind Blast+", do: 1, else: 0)

      assert TurnStats.get(done, "p").hits_dealt == 1

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- MindBlast.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "Master of Strategy grows the hand; consecutive physical copies read the shrinking hand live" do
    for card <- MindBlast.definitions() do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle("idle", :skill)], %{
          "master" => "BGMaster of Strategy",
          "first" => card.key,
          "second" => card.key,
          "a" => "idle",
          "b" => "idle",
          "c" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 4, strength: 2, weak: 1),
          "e" => Actor.new(:enemy, 100, 100, block: 2, vulnerable: 1)
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["master", "first", "second"],
            draw: ["a", "b", "c"],
            known_top: ["c", "b", "a"]
          )
        )

      {ready, _} = CardPlay.play(state, catalog, "p", Action.play_card("master"))
      {first, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("first", "e"))
      extra = if card.key == "BGMind Blast+", do: 1, else: 0
      hit = Enum.find(trace, &(&1.op == :hit))
      assert {hit.base_amount, hit.block_consumed, hit.hp_lost} == {4 + extra, 2, 4 + extra}
      {done, trace} = CardPlay.play(first, catalog, "p", Action.play_card("second", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).base_amount == 3 + extra
      assert State.actor!(done, "e").hp == 91 - 2 * extra
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").hand == ["c", "b", "a"]
      assert State.zones!(done, "p").discard == ["first", "second"]
      assert State.zones!(done, "p").exhaust == ["master"]
    end
  end

  test "both upgrades require two Energy even when their computed damage is zero or one" do
    for card <- MindBlast.definitions() do
      catalog = Catalog.new(MindBlast.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      action = Action.play_card("copy", "e")
      refute action in CardPlay.legal_actions(state, catalog, "p")
      assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
    end
  end
end
