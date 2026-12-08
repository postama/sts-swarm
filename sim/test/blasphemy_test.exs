defmodule Spire.BlasphemyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    PowerChange,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp build(hand, draw \\ []) do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGBlasphemy",
        "up" => "BGBlasphemy+",
        "one" => "BGStrike_W",
        "two" => "BGStrike_W",
        "sentinel" => "BGSentinel",
        "daze" => "BGDazed"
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

  test "actual source draw-pile plays and triple-Attack follow-ups verify both variants and stacks" do
    assert Spire.BulkHandCardFixture.verify(Cards.Blasphemy, "blasphemy", draw_exhaust: true) ==
             192

    assert Spire.GrantCardFixture.verify(
             Cards.Blasphemy,
             Powers.TripleAttack.definition(),
             "blasphemy_sequences"
           ) == 24

    assert Powers.fetch!("BGTripleAttackPower") == Powers.TripleAttack.definition()
    for card <- Cards.Blasphemy.definitions(), do: assert(Cards.fetch!(card.key) == card)
    refute Cards.Blasphemy.base().retain
    assert Cards.Blasphemy.upgraded().retain
  end

  test "each Blasphemy stack waits for a separate Attack and copies cannot consume the next stack" do
    {state, catalog} = build(["base", "up", "one", "two"])
    {state, _} = play(state, catalog, "base")
    {state, _} = play(state, catalog, "up")
    assert state.powers["p"]["BGTripleAttackPower"].stacks == 2
    assert State.zones!(state, "p").exhaust == ["base", "up"]
    {state, _} = play(state, catalog, "one", "e")
    assert State.actor!(state, "e").hp == 97
    assert state.powers["p"]["BGTripleAttackPower"].stacks == 1
    {done, _} = play(state, catalog, "two", "e")
    assert State.actor!(done, "e").hp == 94
    assert State.actor!(done, "p").energy == 0
    assert done.powers == %{}
    assert TurnStats.get(done, "p").cards_played == 8
    assert TurnStats.get(done, "p").attacks_played == 6
    assert State.zones!(done, "p").discard == ["one", "two"]
    assert done.card_copies == %{}
  end

  test "printed grant-before-Exhaust order, physical Daze supply and Sentinel callbacks are preserved" do
    {state, catalog} = build(["base"], ["sentinel", "daze"])
    {waiting, trace} = play(state, catalog, "base")
    assert waiting.powers["p"]["BGTripleAttackPower"].stacks == 1
    assert State.zones!(waiting, "p").draw == []
    assert State.zones!(waiting, "p").supply == ["daze"]
    assert State.zones!(waiting, "p").exhaust == ["sentinel", "base"]
    assert TurnStats.get(waiting, "p").cards_exhausted == 3

    assert Enum.find_index(trace, &(&1.op == :apply_power)) <
             Enum.find_index(trace, &(&1.op == :move_card))

    [id] = Reactions.available(waiting)

    {done, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(waiting)), id, catalog: catalog)

    assert State.actor!(done, "p").energy == 6
  end

  test "unused triple-Attack grants expire at the shared end-turn boundary" do
    {state, catalog} = build(["up"])
    {state, _} = play(state, catalog, "up")
    {done, _} = PowerChange.expire_after_end_turn(state, "p")
    assert done.powers == %{}
    assert State.zones!(done, "p").exhaust == ["up"]
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end
end
