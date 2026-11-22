defmodule Spire.MadnessTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  alias Spire.Content.BoardGame.Cards.Madness

  test "16 Python catalog plays verify zero cost, Exhaust and upgrade Retain" do
    assert Spire.CatalogFixture.verify(Madness, "madness") == 16
    for c <- Madness.definitions(), do: assert(Cards.fetch!(c.key) == c)
    power = Powers.FreeCard.definition()
    assert Powers.fetch!(power.key) == power
    assert {power.max_stacks, power.duration} == {1, :end_turn}
  end

  test "Madness makes actual Attacks, Skills, Powers and X cards playable with no Energy or Miracles" do
    for madness <- Madness.definitions(),
        {key, target, x} <- [
          {"BGBludgeon", "e", nil},
          {"BGImpervious", nil, nil},
          {"BGInflame", nil, nil},
          {"BGWorship", nil, 0}
        ] do
      catalog = Catalog.new(Cards.definitions(), %{"madness" => madness.key, "next" => key})

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["madness", "next"]))

      action = Action.play_card("next", target, x)
      if is_nil(x), do: refute(action in CardPlay.legal_actions(initial, catalog, "p"))
      {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("madness"))
      assert ready.powers["p"]["BGFreeCardPower"].stacks == 1
      assert action in CardPlay.legal_actions(ready, catalog, "p")

      {done, trace} =
        CardPlay.play(Codec.decode_state(Codec.encode_state(ready)), catalog, "p", action)

      assert State.actor!(done, "p").energy == 0
      assert State.actor!(done, "p").miracles == if(key == "BGWorship", do: 1, else: 0)
      refute Map.has_key?(Map.get(done.powers, "p", %{}), "BGFreeCardPower")
      assert State.zones!(done, "p").exhaust |> hd() == "madness"
      assert Enum.any?(trace, &(&1.op == :card_rule_consumed))

      assert CardPlay.preview(ready, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "unspent waiver expires while upgraded Madness retains its physical copy into the next turn" do
    catalog = Catalog.new(Cards.definitions(), %{"base" => "BGMadness", "up" => "BGMadness+"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["base", "up"]))

    state = %{state | die: %Die{initial: 3, face: 3, locked: true}}

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {ready, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {done, trace} = Combat.step(ready, :end_turn)
    assert done.turn == 2
    assert State.zones!(done.state, "p").hand == ["up"]
    assert State.zones!(done.state, "p").retained == ["up"]
    assert done.state.powers == %{}
    assert Combat.preview(ready, :end_turn).status == :requires_chance
    assert Enum.any?(trace, &match?(%{op: :remove_power, reason: :end_turn_expiry}, &1))
    assert Codec.decode_combat(Codec.encode_combat(done)) == done
  end

  test "repeated applications cap at one source and a second Madness consumes then renews it" do
    power = Powers.FreeCard.definition()
    catalog = Catalog.new(Cards.definitions(), %{"a" => "BGMadness", "b" => "BGMadness"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    {ready, _} = CardPlay.play(state, catalog, "p", Action.play_card("a"))

    {ready, _} =
      PowerChange.resolve(
        ready,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 3))
      )

    assert ready.powers["p"][power.key].stacks == 1
    {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("b"))
    assert done.powers["p"][power.key].stacks == 1
    assert State.zones!(done, "p").exhaust == ["a", "b"]
    assert Enum.count(trace, &(&1.op == :card_rule_consumed)) == 1
  end
end
