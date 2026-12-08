defmodule Spire.ForesightCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Foresight

  test "16 actual Python plays verify cost, persistent placement and no immediate inspection" do
    assert Spire.CatalogFixture.verify(Foresight, "foresight_card") == 16

    for {card, count} <- [{Foresight.base(), 3}, {Foresight.upgraded(), 4}] do
      catalog = Catalog.new(Foresight.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert done.powers["p"]["BGForesightPower"].stacks == count
      assert State.actor!(done, "p").energy == 0
      assert done.pending_choice == nil
      assert Reactions.available(done) == []
      assert State.zones!(done, "p").powers == ["copy"]
      assert Cards.fetch!(card.key) == card
      assert card.rarity == :uncommon
      assert card.character == :watcher
    end
  end

  defp setup do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    draw = Enum.map(0..7, &"d#{&1}")

    catalog =
      Catalog.new(
        Foresight.definitions() ++ [idle],
        Map.new(draw, &{&1, "idle"})
        |> Map.merge(%{"base" => "BGForesight", "up" => "BGForesight+"})
      )

    state =
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 40, 40)},
        42
      )
      |> State.put_zones("p", Zones.new(hand: ["base", "up"], draw: draw))

    state = %{state | die: %Die{initial: 4, face: 4, locked: true}}

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 2
      )

    {combat, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("up")})
    assert State.actor!(combat.state, "p").energy == 1
    assert combat.state.pending_choice == nil
    assert State.zones!(combat.state, "p").powers == ["base", "up"]
    assert combat.state.powers["p"]["BGForesightPower"].stacks == 7
    {before, _} = Combat.step(combat, :end_turn)
    assert before.turn == 2
    assert before.phase == :draw
    assert State.zones!(before.state, "p").hand == []
    assert before.state.die.face == nil
    [id] = Reactions.available(before.state)
    assert Combat.preview(before, {:reaction, id}).status == :requires_chance
    {choosing, _} = Combat.step(before, {:reaction, id})
    assert choosing.state.pending_choice.candidates == Enum.map(7..1//-1, &"d#{&1}")
    assert choosing.state.pending_choice.maximum == 7
    choosing
  end

  test "two physical cards combine inspection counts; kept and discarded windows shape draws without recycling the Powers" do
    choosing = setup()

    for selected <- [[], choosing.state.pending_choice.candidates] do
      assert_raise ArgumentError, fn ->
        Combat.step(choosing, {:choose_scry_discards, ["base"]})
      end

      choosing = Codec.decode_combat(Codec.encode_combat(choosing))
      preview = Combat.preview(choosing, {:choose_scry_discards, selected})
      assert preview.status == :requires_chance
      assert preview.blocked_effect.op == if(selected == [], do: :roll_die, else: :draw)
      {drawn, _} = Combat.step(choosing, {:choose_scry_discards, selected})
      zones = State.zones!(drawn.state, "p")
      assert length(zones.hand) == 2
      assert zones.powers == ["base", "up"]
      assert drawn.state.powers["p"]["BGForesightPower"].stacks == 7
      assert Enum.sort(zones.hand ++ zones.draw ++ zones.discard) == Enum.map(0..7, &"d#{&1}")

      if selected == [] do
        assert zones.hand == ["d7", "d6"]
        assert zones.known_top == ["d5", "d4", "d3", "d2", "d1"]
      else
        assert hd(zones.hand) == "d0"
        assert zones.known_top == []
      end

      {ending, _} = Combat.step(drawn, :end_turn)

      before =
        Enum.reduce(zones.hand, ending, fn copy, acc ->
          {next, _} = Combat.step(acc, {:discard, copy})
          next
        end)

      assert before.turn == 3
      assert before.phase == :draw
      assert before.state.die.face == nil
      [id] = Reactions.available(before.state)
      {looked, _} = Combat.step(before, {:reaction, id})
      assert length(looked.state.pending_choice.candidates) == 6
      assert looked.state.pending_choice.maximum == 6
      assert looked.state.powers["p"]["BGForesightPower"].stacks == 7
      assert State.zones!(looked.state, "p").powers == ["base", "up"]
      assert Codec.decode_combat(Codec.encode_combat(looked)) == looked
    end
  end
end
