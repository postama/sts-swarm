defmodule Spire.VigilanceTest do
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
    Quantity,
    Reactions,
    Stance,
    StanceChange,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Vigilance
  @fixtures __DIR__ |> Path.join("fixtures/vigilance.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "144 Python cases compare capped Block, stance entry and rejected unaffordable plays" do
    assert length(@fixtures["cases"]) == 144

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(Vigilance.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"], block: example["block"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      action = Action.play_card(example["key"])

      assert CardPlay.legal_actions(initial, catalog, "p") ==
               if(example["played"], do: [action], else: [])

      done =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)

          assert Enum.find_index(trace, &(&1.op == :gain_block)) <
                   Enum.find_index(trace, &(&1.op == :change_stance))

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
          initial
        end

      assert State.actor!(done, "p").block == example["after"]["block"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.stance!(done, "p") == stance(example["after"]["stance"])

      assert TurnStats.get(done, "p").stance_changes ==
               if(example["after"]["changed"], do: 1, else: 0)

      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- Vigilance.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "Vigilance then Eruption spends Block on Wrath damage before the enemy hit and next-turn reset" do
    for {card, block} <- [{Vigilance.base(), 2}, {Vigilance.upgraded(), 3}] do
      catalog =
        Catalog.new(Cards.definitions(), %{"vigilance" => card.key, "eruption" => "BGEruption+"})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 50, 50)})
        |> State.put_zones("p", Zones.new(hand: ["vigilance", "eruption"]))

      enemy =
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 2)
        ])

      combat = Combat.new(state, catalog, "p", ["e"], %{"e" => enemy}, hand_size: 1)
      {combat, _} = Combat.start(combat)
      {calm, _} = Combat.step(combat, {:play, Action.play_card("vigilance")})
      assert State.stance!(calm.state, "p") == :calm
      assert State.actor!(calm.state, "p").block == block
      assert State.actor!(calm.state, "p").energy == 1

      {wrath, trace} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(calm)),
          {:play, Action.play_card("eruption", "e")}
        )

      assert Enum.find(trace, &(&1.op == :hit)).amount == 2
      assert State.actor!(wrath.state, "p").energy == 2
      {done, trace} = Spire.CombatTestHelper.end_turn_and_resolve(wrath)
      penalty = Enum.find(trace, &(&1.op == :damage and &1.target == "p"))
      assert {penalty.amount, penalty.block_consumed, penalty.hp_lost} == {1, 1, 0}
      enemy_hit = Enum.find(trace, &(&1.op == :hit and &1.source == "e"))

      assert {enemy_hit.amount, enemy_hit.block_consumed, enemy_hit.hp_lost} ==
               {2, block - 1, 3 - block}

      assert State.actor!(done.state, "p").hp == 7 + block
      assert State.actor!(done.state, "p").block == 0
      assert State.actor!(done.state, "p").energy == 3
      assert State.stance!(done.state, "p") == :wrath
      assert done.phase == :play
    end
  end

  test "Block-triggered stance changes wait for printed Calm entry and ignore zero gains at the cap" do
    for card <- Vigilance.definitions(), block <- [0, 20] do
      catalog = Catalog.new(Vigilance.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2, block: block),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Reactions.register(
          "after-block",
          Trigger.new(:block_gained, StanceChange.new("p", :wrath), actor: "p")
        )

      {queued, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert State.stance!(queued, "p") == :calm
      assert State.actor!(queued, "p").energy == 0
      assert State.zones!(queued, "p").discard == ["copy"]

      if block == 0 do
        [id] = Reactions.available(queued)
        {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
        assert State.stance!(done, "p") == :wrath
        assert State.actor!(done, "p").energy == 2
        assert TurnStats.get(done, "p").stance_changes == 2
      else
        assert Reactions.available(queued) == []
      end
    end
  end
end
