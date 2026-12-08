defmodule Spire.CrushJointsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Reactions,
    Stance,
    StanceChange,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.CrushJoints
  @fixtures __DIR__ |> Path.join("fixtures/crush_joints.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "384 Python plays compare all stances, modifiers and token consumption before reapplication" do
    assert length(@fixtures["cases"]) == 384

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(CrushJoints.definitions(), %{example["key"] => example["key"]})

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
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      action = Action.play_card(example["key"], "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {example["after"]["hp"], example["after"]["block"], example["after"]["vulnerable"]}

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
      assert State.stance!(done, "p") == stance(example["stance"])
      assert Enum.any?(trace, &(&1.op == :apply_vulnerable)) == (example["stance"] == "wrath")

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- CrushJoints.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "queued stance changes cannot alter the printed Wrath condition before cleanup" do
    for card <- CrushJoints.definitions(),
        {before, after_stance, expected} <- [{:neutral, :wrath, 0}, {:wrath, :calm, 1}] do
      catalog = Catalog.new(CrushJoints.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_stance("p", before)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Reactions.register(
          "after-hit",
          Trigger.new(:hit_dealt, StanceChange.new("p", after_stance), actor: "p")
        )

      {queued, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))
      assert State.stance!(queued, "p") == before
      assert State.actor!(queued, "e").vulnerable == expected
      assert State.zones!(queued, "p").discard == ["copy"]
      [id] = Reactions.available(queued)
      {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
      assert State.stance!(done, "p") == after_stance
      assert State.actor!(done, "e").vulnerable == expected
    end
  end

  test "Eruption enables the later debuff and Flying Sleeves benefits only after Crush Joints finishes" do
    for {card, damage} <- [{CrushJoints.base(), 1}, {CrushJoints.upgraded(), 2}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "eruption" => "BGEruption+",
          "crush" => card.key,
          "sleeves" => "BGFlyingSleeves"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["eruption", "crush", "sleeves"]))

      {wrath, _} = CardPlay.play(initial, catalog, "p", Action.play_card("eruption", "e"))
      {debuffed, trace} = CardPlay.play(wrath, catalog, "p", Action.play_card("crush", "e"))
      hit = Enum.find(trace, &(&1.op == :hit))
      assert {hit.amount, hit.target_vulnerable} == {damage + 1, false}
      assert State.actor!(debuffed, "e").vulnerable == 1
      {done, trace} = CardPlay.play(debuffed, catalog, "p", Action.play_card("sleeves", "e"))
      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [4, 4]
      assert State.actor!(done, "e").hp == 89 - damage
      assert State.actor!(done, "e").vulnerable == 0
      assert State.actor!(done, "p").energy == 0
    end
  end

  test "lethal hits do not apply Vulnerable to defeated targets" do
    for card <- CrushJoints.definitions(), another <- [false, true] do
      catalog = Catalog.new(CrushJoints.definitions(), %{"copy" => card.key})
      actors = %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 1, 10)}
      actors = if another, do: Map.put(actors, "other", Actor.new(:enemy, 40, 40)), else: actors

      state =
        State.new(actors)
        |> State.put_stance("p", :wrath)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert State.actor!(done, "e").hp == 0
      assert State.actor!(done, "e").vulnerable == 0
      assert State.outcome(done) == if(another, do: :ongoing, else: :won)

      if another do
        assert Enum.find(trace, &(&1.op == :apply_vulnerable)).ignored_defeated_target
      else
        refute Enum.any?(trace, &(&1.op == :apply_vulnerable))
      end
    end

    assert Enum.all?(
             @fixtures["terminal_examples"],
             &(&1["python_vulnerable"] == 1 and &1["corrected_vulnerable"] == 0)
           )
  end
end
