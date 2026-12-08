defmodule Spire.SwivelTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, PowerChange, Quantity, State, Zones}
  alias Spire.Content.BoardGame.{Cards, Powers}
  alias Spire.Content.BoardGame.Cards.Swivel

  test "16 actual-card fixtures verify cost, capped Block and physical cleanup" do
    assert Spire.CatalogFixture.verify(Swivel, "swivel") == 16
    for c <- Swivel.definitions(), do: assert(Cards.fetch!(c.key) == c)
    power = Powers.FreeAttack.definition()
    assert Powers.fetch!(power.key) == power
    assert {power.max_stacks, power.duration} == {1, :end_turn}
  end

  test "an intervening Skill pays normally and preserves the next-Attack waiver" do
    for c <- Swivel.definitions() do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "swivel" => c.key,
          "defend" => "BGDefend_R",
          "attack" => "BGBludgeon",
          "later" => "BGStrike_R"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["swivel", "defend", "attack", "later"]))

      {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("swivel"))
      assert State.actor!(ready, "p").energy == 1
      assert ready.powers["p"]["BGFreeAttackPower"].stacks == 1
      {ready, _} = CardPlay.play(ready, catalog, "p", Action.play_card("defend"))
      assert State.actor!(ready, "p").energy == 0
      assert ready.powers["p"]["BGFreeAttackPower"].stacks == 1

      {done, trace} =
        CardPlay.play(
          Codec.decode_state(Codec.encode_state(ready)),
          catalog,
          "p",
          Action.play_card("attack", "e")
        )

      assert State.actor!(done, "e").hp == 93
      assert State.actor!(done, "p").block == if(c.key == "BGSwivel", do: 3, else: 4)
      assert done.powers == %{}
      refute Action.play_card("later", "e") in CardPlay.legal_actions(done, catalog, "p")

      assert CardPlay.preview(ready, catalog, "p", Action.play_card("attack", "e")) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "Madness and Swivel overlap on one Attack and both one-use sources are consumed" do
    for key <- ["BGSwift Strike", "BGBludgeon", "BGWhirlwind"] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "swivel" => "BGSwivel",
          "madness" => "BGMadness",
          "attack" => key
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["swivel", "madness", "attack"]))

      {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("swivel"))
      {ready, _} = CardPlay.play(ready, catalog, "p", Action.play_card("madness"))
      assert map_size(ready.powers["p"]) == 2

      action =
        Action.play_card(
          "attack",
          if(key == "BGWhirlwind", do: nil, else: "e"),
          if(key == "BGWhirlwind", do: 0, else: nil)
        )

      {done, trace} = CardPlay.play(ready, catalog, "p", action)
      assert done.powers == %{}
      assert Enum.count(trace, &(&1.op == :card_rule_consumed)) == 2
      assert State.actor!(done, "p").energy == 0
    end
  end

  test "Power caps at one and existing end-turn expiry removes the unspent Attack waiver" do
    power = Powers.FreeAttack.definition()

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new())

    {ready, _} =
      PowerChange.resolve(
        initial,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 4))
      )

    assert ready.powers["p"][power.key].stacks == 1
    {done, _} = PowerChange.expire_after_end_turn(ready, "p")
    assert done.powers == %{}
  end
end
