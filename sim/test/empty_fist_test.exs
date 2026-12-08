defmodule Spire.EmptyFistTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Program,
    Stance,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.EmptyFist
  @fixtures __DIR__ |> Path.join("fixtures/empty_fist.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "384 Python cases compare old-stance damage, Neutral exit, payment and Calm refunds" do
    assert length(@fixtures["cases"]) == 384

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(EmptyFist.definitions(), %{example["key"] => example["key"]})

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

          assert Enum.find_index(trace, &(&1.op == :hit)) <
                   Enum.find_index(trace, &(&1.op == :change_stance))

          assert Enum.find(trace, &(&1.op == :hit)).stance_bonus ==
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
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- EmptyFist.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "Eruption's Wrath benefits Empty Fist's hit, then ends before Flying Sleeves and the end penalty" do
    for {card, damage} <- [{EmptyFist.base(), 2}, {EmptyFist.upgraded(), 3}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "eruption" => "BGEruption+",
          "empty" => card.key,
          "sleeves" => "BGFlyingSleeves"
        })

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["eruption", "empty", "sleeves"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {wrath, _} = Combat.step(combat, {:play, Action.play_card("eruption", "e")})
      {neutral, trace} = Combat.step(wrath, {:play, Action.play_card("empty", "e")})
      assert Enum.find(trace, &(&1.op == :hit)).amount == damage + 1
      assert State.stance!(neutral.state, "p") == :neutral
      {played, trace} = Combat.step(neutral, {:play, Action.play_card("sleeves", "e")})
      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [1, 1]
      assert State.actor!(played.state, "e").hp == 95 - damage
      assert State.actor!(played.state, "p").energy == 0
      {done, trace} = Combat.step(played, :end_turn)
      refute Enum.any?(trace, &(&1.op == :damage and &1.target == "p"))
      assert State.actor!(done.state, "p").hp == 10
      assert State.stance!(done.state, "p") == :neutral
    end
  end

  test "last-enemy defeat stops the exit and refund, while a surviving enemy permits both" do
    for card <- EmptyFist.definitions(), from <- [:calm, :wrath], another <- [false, true] do
      catalog = Catalog.new(EmptyFist.definitions(), %{"copy" => card.key})
      actors = %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 1, 10)}
      actors = if another, do: Map.put(actors, "other", Actor.new(:enemy, 40, 40)), else: actors

      initial =
        State.new(actors)
        |> State.put_stance("p", from)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))
      assert State.stance!(done, "p") == if(another, do: :neutral, else: from)
      assert State.actor!(done, "p").energy == if(another and from == :calm, do: 2, else: 0)
      assert Enum.any?(trace, &(&1.op == :change_stance)) == another
      assert State.outcome(done) == if(another, do: :ongoing, else: :won)
      assert State.zones!(done, "p").discard == ["copy"]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("copy", "e")) == %{
               observation: State.observe(done),
               trace: trace
             }
    end

    for example <- @fixtures["terminal_examples"] do
      assert example["python_stance"] == "neutral"
      assert example["python_energy"] == 2
      assert example["corrected_stance"] == "calm"
    end
  end
end
