defmodule Spire.WallopTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Reactions,
    Stance,
    State,
    Target,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Wallop
  @fixtures __DIR__ |> Path.join("fixtures/wallop.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "768 Python plays compare shields, actual HP loss, overkill, caps and final-enemy correction" do
    assert length(@fixtures["cases"]) == 768

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(Wallop.definitions(), %{example["key"] => example["key"]})

      actors = %{
        "p" =>
          Actor.new(:player, 10, 10,
            energy: example["energy"],
            block: example["block"],
            strength: example["strength"],
            weak: example["weak"]
          ),
        "e" =>
          Actor.new(:enemy, example["hp"], example["hp"],
            block: example["enemy_block"],
            vulnerable: example["vulnerable"]
          )
      }

      actors =
        if example["another"],
          do: Map.put(actors, "other", Actor.new(:enemy, 40, 40)),
          else: actors

      initial =
        State.new(actors, example["seed"])
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      action = Action.play_card(example["key"], "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      done =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)
          gains = Enum.filter(trace, &(&1.op == :gain_block))

          if example["won"] do
            assert gains == []
          else
            [gain] = gains
            hit = Enum.find(trace, &(&1.op == :hit))
            assert gain.amount == hit.hp_lost
            assert gain.block_gained == min(hit.hp_lost, 20 - example["block"])
          end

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
               {example["after"]["hp"], example["after"]["enemy_block"],
                example["after"]["vulnerable"]}

      player = State.actor!(done, "p")

      assert {player.block, player.weak, player.energy} ==
               {example["after"]["block"], example["after"]["weak"], example["after"]["energy"]}

      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert State.stance!(done, "p") == stance(example["stance"])
      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
      if example["another"], do: assert(State.actor!(done, "other").hp == 40)
    end

    for card <- Wallop.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "deferred enemy healing cannot change the HP-loss quantity used by Wallop's printed Block" do
    for {card, loss} <- [{Wallop.base(), 1}, {Wallop.upgraded(), 2}] do
      catalog = Catalog.new(Wallop.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 20, 20, block: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Reactions.register(
          "heal",
          Trigger.new(:damage_hp_lost, Effect.heal("e", Quantity.literal(:hp, 20)), actor: "e")
        )

      {queued, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))
      assert State.actor!(queued, "e").hp == 20 - loss
      assert State.actor!(queued, "p").block == loss
      assert State.zones!(queued, "p").discard == ["copy"]
      [id] = Reactions.available(queued)
      {healed, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
      assert State.actor!(healed, "e").hp == 20
      assert State.actor!(healed, "p").block == loss
    end
  end

  test "Wrath and Vulnerable increase actual HP loss, which feeds Body Slam and damage absorption" do
    for {card, loss} <- [{Wallop.base(), 5}, {Wallop.upgraded(), 7}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "wrath" => "BGCrescendo",
          "wallop" => card.key,
          "slam" => "BGBody Slam+"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 100, 100, block: 1, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["wrath", "wallop", "slam"]))

      enemy =
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 6)
        ])

      combat = Combat.new(initial, catalog, "p", ["e"], %{"e" => enemy}, hand_size: 1)
      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("wrath")})
      {blocked, trace} = Combat.step(combat, {:play, Action.play_card("wallop", "e")})
      hit = Enum.find(trace, &(&1.op == :hit))
      assert {hit.block_consumed, hit.hp_lost} == {1, loss}
      assert State.actor!(blocked.state, "p").block == loss
      {played, trace} = Combat.step(blocked, {:play, Action.play_card("slam", "e")})
      assert Enum.find(trace, &(&1.op == :hit)).amount == loss + 1
      assert State.actor!(played.state, "e").hp == 99 - 2 * loss
      {done, trace} = Spire.CombatTestHelper.end_turn_and_resolve(played)
      penalty = Enum.find(trace, &(&1.op == :damage and &1.target == "p"))
      assert penalty.block_consumed == 1
      enemy_hit = Enum.find(trace, &(&1.op == :hit and &1.source == "e"))
      assert {enemy_hit.block_consumed, enemy_hit.hp_lost} == {min(loss - 1, 6), max(0, 7 - loss)}
      assert State.actor!(done.state, "p").hp == 10 - max(0, 7 - loss)
    end
  end
end
