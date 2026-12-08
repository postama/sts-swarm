defmodule Spire.DemonFormCardTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, Combat, Program, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.DemonForm

  test "16 actual Python plays verify costs, placement and no immediate Strength" do
    assert Spire.CatalogFixture.verify(DemonForm, "demon_form_card") == 16
  end

  test "the Power first grants Strength next turn and changes every hit of later Twin Strikes" do
    for {card, cost} <- [{DemonForm.base(), 3}, {DemonForm.upgraded(), 2}],
        strength <- [0, 7, 8] do
      catalog =
        Catalog.new(Cards.definitions(), %{"demon" => card.key, "attack" => "BGTwin Strike"})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, strength: strength),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["demon", "attack"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("demon")})
      assert State.actor!(combat.state, "p").strength == strength
      assert State.actor!(combat.state, "p").energy == 3 - cost
      assert combat.state.powers["p"]["Demon Form"].stacks == 1
      assert Reactions.available(combat.state) == []

      Enum.reduce(1..2, {combat, 100}, fn round, {current, hp} ->
        old_strength = State.actor!(current.state, "p").strength
        {ending, _} = Combat.step(current, :end_turn)

        ending =
          if {:discard, "attack"} in Combat.legal_actions(ending) do
            {next, _} = Combat.step(ending, {:discard, "attack"})
            next
          else
            ending
          end

        assert State.zones!(ending.state, "p").hand == ["attack"]
        assert State.actor!(ending.state, "p").strength == old_strength
        [id] = Reactions.available(ending.state)

        {ready, trace} =
          Combat.step(Codec.decode_combat(Codec.encode_combat(ending)), {:reaction, id})

        assert Combat.preview(ending, {:reaction, id}) == %{
                 observation: Combat.observe(ready),
                 trace: trace
               }

        expected = min(8, strength + round)
        assert State.actor!(ready.state, "p").strength == expected
        {done, trace} = Combat.step(ready, {:play, Action.play_card("attack", "e")})

        assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.hp_lost) == [
                 1 + expected,
                 1 + expected
               ]

        hp = hp - 2 * (1 + expected)
        assert State.actor!(done.state, "e").hp == hp
        assert State.zones!(done.state, "p").powers == ["demon"]
        assert State.zones!(done.state, "p").discard == ["attack"]
        {done, hp}
      end)
    end
  end

  test "upgrading makes the same one-stack ability affordable at two Energy" do
    catalog = Catalog.new(DemonForm.definitions(), %{"copy" => DemonForm.base().key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: ["copy"]))

    action = Action.play_card("copy")
    refute action in CardPlay.legal_actions(state, catalog, "p")
    assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
    catalog = Catalog.upgrade_copy(catalog, "copy")
    assert action in CardPlay.legal_actions(state, catalog, "p")
    {done, _} = CardPlay.play(state, catalog, "p", action)
    assert done.powers["p"]["Demon Form"].stacks == 1
    assert State.actor!(done, "p").energy == 0
    assert State.actor!(done, "p").strength == 0
  end
end
