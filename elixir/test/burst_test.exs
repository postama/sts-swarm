defmodule Spire.BurstTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardCopy,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    PowerChange,
    Program,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp build(hand, draw \\ []) do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGBurst",
        "up" => "BGBurst+",
        "one" => "BGDefend_G",
        "two" => "BGDefend_G",
        "blind" => "BGBlind",
        "havoc" => "BGHavoc"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100),
        "other" => Actor.new(:enemy, 100, 100)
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

  test "actual source card plays and corrected repeated-grant sequences retain raw Python rejection" do
    assert Spire.CatalogFixture.verify(Cards.Burst, "burst_card") == 16

    assert Spire.GrantCardFixture.verify(
             Cards.Burst,
             Powers.Burst.definition(),
             "burst_sequences"
           ) == 24

    assert Powers.fetch!("BoardGame:BGBurstPower") == Powers.Burst.definition()

    for card <- Cards.Burst.definitions() do
      assert Cards.fetch!(card.key) == card
      refute card.copyable
    end
  end

  test "two Bursts are legal separate plays and wait for two different Skills" do
    {state, catalog} = build(["base", "up", "one", "two"])
    {state, _} = play(state, catalog, "base")
    assert Action.play_card("up") in CardPlay.legal_actions(state, catalog, "p")
    {state, _} = play(state, catalog, "up")
    assert state.powers["p"]["BoardGame:BGBurstPower"].stacks == 2
    assert TurnStats.get(state, "p").cards_played == 2
    {state, _} = play(state, catalog, "one")
    assert State.actor!(state, "p").block == 2
    assert state.powers["p"]["BoardGame:BGBurstPower"].stacks == 1
    {done, _} = play(state, catalog, "two")
    assert State.actor!(done, "p").block == 4
    assert done.powers == %{}
    assert TurnStats.get(done, "p").skills_played == 6
    assert State.zones!(done, "p").discard == ["base", "up", "one", "two"]
  end

  test "Burst cannot be copied, and its unused grant expires" do
    {state, catalog} = build(["base"])
    {unchanged, trace} = Program.run(state, CardCopy.new("p", "base"), catalog: catalog)
    assert unchanged == state
    assert hd(trace).reason == :ineligible
    {state, _} = play(state, catalog, "base")
    {done, _} = PowerChange.expire_after_end_turn(state, "p")
    assert done.powers == %{}
  end

  test "Blind's copy can choose a different target while the physical original stays aside" do
    {state, catalog} = build(["base", "blind"])
    {state, _} = play(state, catalog, "base")
    {waiting, _} = play(state, catalog, "blind", "e")
    assert Choices.available(waiting) == ["e", "other"]
    assert State.zones!(waiting, "p").playing == ["blind"]

    {done, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "other", combat: true)

    assert State.actor!(done, "e").weak == 1
    assert State.actor!(done, "other").weak == 1
    assert State.zones!(done, "p").discard == ["base"]
    assert State.zones!(done, "p").exhaust == ["blind"]
    assert TurnStats.get(done, "p").skills_played == 3
  end
end
