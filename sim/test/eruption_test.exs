defmodule Spire.EruptionTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Codec, Stance, State, TurnStats, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Eruption
  @fixtures __DIR__ |> Path.join("fixtures/eruption.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "384 Python cases compare affordability, old-stance hits, cap-limited Calm exit and Wrath entry" do
    assert length(@fixtures["cases"]) == 384

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(Eruption.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: example["energy"],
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
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      action = Action.play_card(example["key"], "e")

      assert CardPlay.legal_actions(initial, catalog, "p") ==
               if(example["played"], do: [action], else: [])

      done =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)
          hit = Enum.find_index(trace, &(&1.op == :hit))
          change = Enum.find_index(trace, &(&1.op == :change_stance))
          assert hit < change

          assert Enum.at(trace, hit).stance_bonus ==
                   if(example["stance"] == "wrath", do: 1, else: 0)

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
          initial
        end

      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {example["after"]["hp"], example["after"]["block"], example["after"]["vulnerable"]}

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.stance!(done, "p") == stance(example["after"]["stance"])

      assert TurnStats.get(done, "p").stance_changes ==
               if(example["after"]["changed"], do: 1, else: 0)

      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- Eruption.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "lethal last-enemy hits stop before stance/refund; a surviving second enemy permits both" do
    for {card, cost} <- [{Eruption.base(), 2}, {Eruption.upgraded(), 1}],
        another <- [false, true] do
      catalog = Catalog.new(Eruption.definitions(), %{"copy" => card.key})

      actors = %{
        "p" => Actor.new(:player, 10, 10, energy: cost, weak: 1),
        "e" => Actor.new(:enemy, 1, 10, strength: 2, weak: 2, vulnerable: 1)
      }

      actors = if another, do: Map.put(actors, "other", Actor.new(:enemy, 40, 40)), else: actors

      initial =
        State.new(actors)
        |> State.put_stance("p", :calm)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))
      assert State.actor!(done, "e").hp == 0
      assert State.actor!(done, "e").weak == 0
      assert State.actor!(done, "e").vulnerable == 0
      assert State.stance!(done, "p") == if(another, do: :wrath, else: :calm)
      assert State.actor!(done, "p").energy == if(another, do: 2, else: 0)
      assert Enum.any?(trace, &(&1.op == :change_stance)) == another
      assert State.outcome(done) == if(another, do: :ongoing, else: :won)
      assert State.zones!(done, "p").discard == ["copy"]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("copy", "e")) == %{
               observation: State.observe(done),
               trace: trace
             }
    end

    for example <- @fixtures["terminal_examples"] do
      assert example["enemy_hp"] == 0
      assert example["python_stance"] == "wrath"
      assert example["python_energy"] == 2
    end
  end

  test "Tranquility enables the Calm refund after Eruption's hit, and later Flying Sleeves gets Wrath's bonus" do
    for {card, cost} <- [{Eruption.base(), 2}, {Eruption.upgraded(), 1}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "calm" => "BGTranquility",
          "eruption" => card.key,
          "sleeves" => "BGFlyingSleeves"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 4),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["calm", "eruption", "sleeves"]))

      {calm, _} = CardPlay.play(initial, catalog, "p", Action.play_card("calm"))
      {wrath, trace} = CardPlay.play(calm, catalog, "p", Action.play_card("eruption", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).amount == 2
      assert State.stance!(wrath, "p") == :wrath
      {done, trace} = CardPlay.play(wrath, catalog, "p", Action.play_card("sleeves", "e"))
      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [2, 2]
      assert State.actor!(done, "e").hp == 94
      assert State.actor!(done, "p").energy == 4 - cost
      assert TurnStats.get(done, "p").stance_changes == 2
    end
  end
end
