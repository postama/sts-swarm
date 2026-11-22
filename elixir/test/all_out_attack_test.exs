defmodule Spire.AllOutAttackTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    EnemyLayout,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.AllOutAttack
  @fixtures __DIR__ |> Path.join("fixtures/all_out_attack.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "actual Python row and discard transitions preserve modifiers, Boss inclusion and cleanup corrections" do
    assert length(@fixtures["cases"]) == 144

    for c <- AllOutAttack.definitions() do
      assert Cards.fetch!(c.key) == c
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "unfamiliar"}) == Card.mechanics(c)
    end

    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          AllOutAttack.definitions() ++ [idle()],
          Map.new(["a", "b", "old"], &{&1, "idle"}) |> Map.put(key, key)
        )

      actors =
        Map.new(0..3, fn i ->
          {"e#{i}",
           Actor.new(:enemy, example["hp"], 40,
             block: example["block"],
             vulnerable: example["vulnerable"]
           )}
        end)
        |> Map.put(
          "p",
          Actor.new(:player, 10, 10,
            energy: 1,
            strength: example["strength"],
            weak: example["weak"]
          )
        )

      initial =
        State.new(actors, example["seed"])
        |> State.put_zones("p", Zones.new(hand: [key | example["held"]], discard: ["old"]))
        |> EnemyLayout.put_row("e2", 1)
        |> EnemyLayout.put_row("e3", 1)
        |> EnemyLayout.put_boss("e3")

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
      assert CardPlay.preview(initial, catalog, "p", action) == Choices.result(waiting, trace)
      assert Choices.available(waiting) == Enum.map(example["rows"], &"e#{&1["target"]}")

      for row <- example["rows"] do
        target = "e#{row["target"]}"

        {hit, trace} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target, combat: true)

        assert Choices.preview(waiting, target, combat: true) == Choices.result(hit, trace)

        selections =
          for result <- row["results"], result["selected"] != :null, do: result["selected"]

        assert Choices.available(hit) == selections
        if selections != [], do: assert(State.zones!(hit, "p").playing == [key])

        for result <- row["results"] do
          {done, trace} =
            if result["selected"] != :null,
              do: Choices.resolve(hit, result["selected"], combat: true),
              else: {hit, []}

          if result["selected"] != :null do
            assert Choices.preview(hit, result["selected"], combat: true) ==
                     Choices.result(done, trace)
          end

          expected = result["after"]

          for {enemy, i} <- Enum.with_index(expected["enemies"]) do
            actual = State.actor!(done, "e#{i}")

            assert {actual.hp, actual.block, actual.vulnerable, actual.weak} ==
                     {enemy["hp"], enemy["block"], enemy["vulnerable"], enemy["weak"]}
          end

          assert State.zones!(done, "p").hand == expected["hand"]
          assert State.zones!(done, "p").discard == expected["discard"]
          assert Enum.sort(expected["discard"]) == Enum.sort(expected["python_discard"])
          assert State.zones!(done, "p").playing == []
          assert State.actor!(done, "p").energy == expected["energy"]
          assert State.actor!(done, "p").weak == expected["weak"]
          assert TurnStats.get(done, "p").manual_discards == expected["manual_discards"]
          assert TurnStats.get(done, "p").discard_actions == if(selections == [], do: 0, else: 1)
          assert TurnStats.get(done, "p").attacks_played == 1
          assert done.rng.state == expected["rng_state"]
          assert Codec.decode_state(Codec.encode_state(done)) == done
        end
      end
    end
  end

  test "discard callbacks wait until row damage and physical-card cleanup finish" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "attack" => "BGAllOutAttack",
        "reflex" => "BGReflex",
        "power" => "BGAfterImage",
        "draw" => "idle"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "a" => Actor.new(:enemy, 10, 10),
        "b" => Actor.new(:enemy, 10, 10)
      })
      |> State.put_zones("p", Zones.new(hand: ["power", "attack", "reflex"], draw: ["draw"]))

    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("power"))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("attack"))
    {hit, _} = Choices.resolve(waiting, "a", combat: true)
    assert Reactions.available(hit) == []
    {queued, _} = Choices.resolve(hit, ["reflex"], combat: true)
    assert State.zones!(queued, "p").discard == ["reflex", "attack"]
    assert State.actor!(queued, "a").hp == 8
    assert State.actor!(queued, "b").hp == 8
    assert length(Reactions.available(queued)) == 2
    assert State.zones!(queued, "p").hand == []
  end

  test "immediate victory skips the remaining discard text" do
    catalog =
      Catalog.new(AllOutAttack.definitions() ++ [idle()], %{
        "attack" => "BGAllOutAttack",
        "held" => "idle"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 1, 10)})
      |> State.put_zones("p", Zones.new(hand: ["attack", "held"]))

    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("attack"))
    {done, _} = Choices.resolve(waiting, "e", combat: true)
    assert State.outcome(done) == :won
    assert done.pending_choice == nil
    assert State.zones!(done, "p").hand == ["held"]
    assert State.zones!(done, "p").discard == ["attack"]
    assert TurnStats.get(done, "p").manual_discards == 0
  end
end
