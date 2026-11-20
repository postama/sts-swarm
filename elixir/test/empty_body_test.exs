defmodule Spire.EmptyBodyTest do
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
  alias Spire.Content.BoardGame.Cards.EmptyBody
  @fixtures __DIR__ |> Path.join("fixtures/empty_body.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "192 Python cases compare capped Block before Neutral entry, payment and Calm refunds" do
    assert length(@fixtures["cases"]) == 192

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(EmptyBody.definitions(), %{example["key"] => example["key"]})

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

    for card <- EmptyBody.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "leaving Wrath removes the later hit bonus and end damage, preserving Block for the enemy" do
    for {card, block} <- [{EmptyBody.base(), 2}, {EmptyBody.upgraded(), 3}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "wrath" => "BGCrescendo",
          "empty" => card.key,
          "sleeves" => "BGFlyingSleeves"
        })

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
        |> State.put_zones("p", Zones.new(hand: ["wrath", "empty", "sleeves"]))

      enemy =
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 3)
        ])

      combat = Combat.new(state, catalog, "p", ["e"], %{"e" => enemy}, hand_size: 1)
      {combat, _} = Combat.start(combat)
      {wrath, _} = Combat.step(combat, {:play, Action.play_card("wrath")})
      assert State.stance!(wrath.state, "p") == :wrath
      {neutral, _} = Combat.step(wrath, {:play, Action.play_card("empty")})
      assert State.stance!(neutral.state, "p") == :neutral
      assert State.actor!(neutral.state, "p").block == block

      {attacked, trace} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(neutral)),
          {:play, Action.play_card("sleeves", "e")}
        )

      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [1, 1]
      {done, trace} = Combat.step(attacked, :end_turn)
      refute Enum.any?(trace, &(&1.op == :damage and &1.target == "p"))
      hit = Enum.find(trace, &(&1.op == :hit and &1.source == "e"))
      assert {hit.block_consumed, hit.hp_lost} == {block, 3 - block}
      assert State.actor!(done.state, "p").hp == 7 + block
      assert State.stance!(done.state, "p") == :neutral
    end
  end

  test "Block-triggered Calm entry waits for Neutral and does not refund the old Calm twice" do
    for card <- EmptyBody.definitions(), block <- [0, 20] do
      catalog = Catalog.new(EmptyBody.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: block),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_stance("p", :calm)
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Reactions.register(
          "after-block",
          Trigger.new(:block_gained, StanceChange.new("p", :calm), actor: "p")
        )

      {queued, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert State.stance!(queued, "p") == :neutral
      assert State.actor!(queued, "p").energy == 2
      assert State.zones!(queued, "p").discard == ["copy"]
      assert TurnStats.get(queued, "p").stance_changes == 1
      assert Enum.count(trace, &(&1.op == :gain_energy)) == 1

      if block == 0 do
        [id] = Reactions.available(queued)
        {done, trace} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
        assert State.stance!(done, "p") == :calm
        assert State.actor!(done, "p").energy == 2
        assert TurnStats.get(done, "p").stance_changes == 2
        refute Enum.any?(trace, &(&1.op == :gain_energy))
      else
        assert Reactions.available(queued) == []
      end
    end
  end
end
