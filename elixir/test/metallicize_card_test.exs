defmodule Spire.MetallicizeCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.Metallicize

  test "16 Python plays verify costs, Power placement and unchanged Block before turn end" do
    assert Spire.CatalogFixture.verify(Metallicize, "metallicize_card") == 16
  end

  test "two physical Power copies stack and protect successive enemy turns without returning to the deck" do
    for {card, cost} <- [{Metallicize.base(), 1}, {Metallicize.upgraded(), 0}] do
      catalog = Catalog.new(Metallicize.definitions(), %{"a" => card.key, "b" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

      enemy =
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 3)
        ])

      combat = Combat.new(state, catalog, "p", ["e"], %{"e" => enemy}, hand_size: 1)
      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("a")})
      {combat, _} = Combat.step(combat, {:play, Action.play_card("b")})
      assert State.actor!(combat.state, "p").block == 0
      assert State.actor!(combat.state, "p").energy == 3 - 2 * cost
      assert combat.state.powers["p"]["Metallicize"].stacks == 2
      assert State.zones!(combat.state, "p").powers == ["a", "b"]

      Enum.reduce([9, 8], combat, fn hp, current ->
        {waiting, trace} = Combat.step(current, :end_turn)

        assert Combat.preview(current, :end_turn) == %{
                 observation: Combat.observe(waiting),
                 trace: trace
               }

        [id] = Reactions.available(waiting.state)

        {next, _} =
          Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})

        assert next.phase == :play
        assert State.actor!(next.state, "p").hp == hp
        assert State.actor!(next.state, "p").block == 0
        assert State.actor!(next.state, "p").energy == 3
        assert next.state.powers["p"]["Metallicize"].stacks == 2
        zones = State.zones!(next.state, "p")
        assert zones.powers == ["a", "b"]
        assert zones.hand ++ zones.draw ++ zones.discard ++ zones.exhaust == []
        next
      end)
    end
  end

  test "base requires one Energy and upgrading preserves the ability while removing the cost" do
    catalog = Catalog.new(Metallicize.definitions(), %{"copy" => Metallicize.base().key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: ["copy"]))

    action = Action.play_card("copy")
    refute action in CardPlay.legal_actions(state, catalog, "p")
    assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
    catalog = Catalog.upgrade_copy(catalog, "copy")
    assert action in CardPlay.legal_actions(state, catalog, "p")
    {done, _} = CardPlay.play(state, catalog, "p", action)
    assert done.powers["p"]["Metallicize"].stacks == 1
    assert State.actor!(done, "p").energy == 0
    assert State.actor!(done, "p").block == 0
  end
end
