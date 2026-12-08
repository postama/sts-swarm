defmodule Spire.DoubleTapTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardFilter,
    CardPlay,
    CardPlayRule,
    Catalog,
    Codec,
    Power,
    PowerChange,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp build(hand, draw \\ []) do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGDouble Tap",
        "up" => "BGDouble Tap+",
        "one" => "BGStrike_R",
        "two" => "BGStrike_R",
        "skill" => "BGDefend_R",
        "havoc" => "BGHavoc"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: hand, draw: draw, known_top: Enum.reverse(draw)))

    {state, catalog}
  end

  defp play(state, catalog, copy, target \\ nil),
    do:
      CardPlay.play(
        Codec.decode_state(Codec.encode_state(state)),
        catalog,
        "p",
        Action.play_card(copy, target)
      )

  test "Combat preview of Havoc with a waiting multiplier stops at hidden draw" do
    {state, catalog} = build(["base", "havoc"], ["one"])
    {state, _} = play(state, catalog, "base")
    state = State.put_zones(state, "p", %{State.zones!(state, "p") | known_top: []})
    state = %{state | die: %Spire.Die{initial: 3, face: 3, locked: true}}
    enemies = Map.keys(state.actors) -- ["p"]

    combat =
      Spire.Combat.new(
        state,
        catalog,
        "p",
        enemies,
        Map.new(enemies, &{&1, Spire.Program.sequence([])}),
        phase: :play,
        turn: 1
      )

    assert Spire.Combat.preview(combat, {:play, Action.play_card("havoc")}).status ==
             :requires_chance

    assert State.zones!(combat.state, "p").draw == ["one"]
    assert combat.state.rng == state.rng
  end

  test "16 actual source card plays verify costs and grants; definitions are registered" do
    assert Spire.CatalogFixture.verify(Cards.DoubleTap, "double_tap_card") == 16
    assert Powers.fetch!("BGDouble Attack") == Powers.DoubleAttack.definition()

    for card <- Cards.DoubleTap.definitions() do
      assert Cards.fetch!(card.key) == card
      assert card.replayable == (card.key == "BGDouble Tap+")
      assert card.copyable
    end
  end

  test "two physical Double Taps wait for two Attacks and do not copy intervening Skills" do
    {state, catalog} = build(["base", "up", "skill", "one", "two"])
    {state, _} = play(state, catalog, "base")
    {state, _} = play(state, catalog, "up")
    assert state.powers["p"]["BGDouble Attack"].stacks == 2
    {state, _} = play(state, catalog, "skill")
    assert State.actor!(state, "p").block == 1
    assert state.powers["p"]["BGDouble Attack"].stacks == 2
    {state, _} = play(state, catalog, "one", "e")
    assert State.actor!(state, "e").hp == 98
    assert state.powers["p"]["BGDouble Attack"].stacks == 1
    {done, _} = play(state, catalog, "two", "e")
    assert State.actor!(done, "e").hp == 96
    assert done.powers == %{}
    assert State.actor!(done, "p").energy == 2
    assert State.zones!(done, "p").discard == ["base", "up", "skill", "one", "two"]
    assert TurnStats.get(done, "p").cards_played == 7
    assert TurnStats.get(done, "p").attacks_played == 4
  end

  test "real Havoc's free Attack consumes the grant and retains the child's Exhaust destination" do
    {state, catalog} = build(["base", "havoc"], ["one"])
    {state, _} = play(state, catalog, "base")
    {done, _} = play(state, catalog, "havoc")
    assert State.actor!(done, "e").hp == 98
    assert State.actor!(done, "p").energy == 4
    assert done.powers == %{}
    assert State.zones!(done, "p").exhaust == ["one"]
    assert State.zones!(done, "p").discard == ["base", "havoc"]
    assert done.card_copies == %{}
    assert TurnStats.get(done, "p").cards_played == 4
  end

  test "Double Tap cannot consume a Skill replay grant, and unused Attack stacks expire" do
    {state, catalog} = build(["base"])

    power =
      Power.new("skill-replay", [],
        duration: :end_turn,
        card_rules: [CardPlayRule.new(CardFilter.kind(:skill), copies: 1, consume: 1)]
      )

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 1))
      )

    {state, _} = play(state, catalog, "base")
    assert state.powers["p"]["skill-replay"].stacks == 1
    assert state.powers["p"]["BGDouble Attack"].stacks == 1
    assert TurnStats.get(state, "p").cards_played == 1
    {done, _} = PowerChange.expire_after_end_turn(state, "p")
    assert done.powers == %{}
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end
end
