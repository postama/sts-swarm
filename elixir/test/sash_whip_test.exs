defmodule Spire.SashWhipTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    Reactions,
    Stance,
    StanceChange,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.SashWhip
  @fixtures __DIR__ |> Path.join("fixtures/sash_whip.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "288 Python plays compare all stances, hit modifiers, conditional Weak and caps" do
    assert length(@fixtures["cases"]) == 288

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(SashWhip.definitions(), %{example["key"] => example["key"]})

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
                weak: example["enemy_weak"],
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

      assert {enemy.hp, enemy.block, enemy.vulnerable, enemy.weak} == {
               example["after"]["hp"],
               example["after"]["block"],
               example["after"]["vulnerable"],
               example["after"]["enemy_weak"]
             }

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
      assert State.stance!(done, "p") == stance(example["stance"])
      assert Enum.any?(trace, &(&1.op == :apply_weak)) == (example["stance"] == "calm")

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- SashWhip.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "hit-triggered stance changes wait until the printed Calm predicate and cleanup finish" do
    for {card, weak} <- [{SashWhip.base(), 1}, {SashWhip.upgraded(), 2}],
        {before, after_stance, expected} <- [{:neutral, :calm, 0}, {:calm, :wrath, weak}] do
      catalog = Catalog.new(SashWhip.definitions(), %{"copy" => card.key})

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
      assert State.actor!(queued, "e").weak == expected
      assert State.zones!(queued, "p").discard == ["copy"]
      [id] = Reactions.available(queued)
      {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
      assert State.stance!(done, "p") == after_stance
      assert State.actor!(done, "e").weak == expected
    end
  end

  test "lethal hits never add Weak back to a defeated target, even if another enemy survives" do
    for card <- SashWhip.definitions(), another <- [false, true] do
      catalog = Catalog.new(SashWhip.definitions(), %{"copy" => card.key})

      actors = %{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e" => Actor.new(:enemy, 1, 10, weak: 1)
      }

      actors = if another, do: Map.put(actors, "other", Actor.new(:enemy, 40, 40)), else: actors

      state =
        State.new(actors)
        |> State.put_stance("p", :calm)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert State.actor!(done, "e").hp == 0
      assert State.actor!(done, "e").weak == 0
      assert State.outcome(done) == if(another, do: :ongoing, else: :won)
      assert State.zones!(done, "p").discard == ["copy"]

      if another do
        assert Enum.find(trace, &(&1.op == :apply_weak)).ignored_defeated_target
      else
        refute Enum.any?(trace, &(&1.op == :apply_weak))
      end
    end

    assert Enum.all?(
             @fixtures["terminal_examples"],
             &(&1["python_weak"] > 0 and &1["corrected_weak"] == 0)
           )
  end

  test "Tranquility's Calm enables Weak on the next Sash Whip and reduces both enemy hits" do
    for {card, amount} <- [{SashWhip.base(), 1}, {SashWhip.upgraded(), 2}] do
      catalog = Catalog.new(Cards.definitions(), %{"calm" => "BGTranquility", "sash" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 50, 50)
        })
        |> State.put_zones("p", Zones.new(hand: ["calm", "sash"]))

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("calm"))
      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("sash", "e"))
      assert State.actor!(state, "e").hp == 48
      assert State.actor!(state, "e").weak == amount

      {done, trace} =
        Program.run(
          state,
          Program.hits("e", ["p"], [Quantity.literal(:damage, 3)], Quantity.literal(:count, 2))
        )

      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [2, 2]
      assert State.actor!(done, "p").hp == 6
      assert State.actor!(done, "e").weak == amount - 1
    end
  end
end
