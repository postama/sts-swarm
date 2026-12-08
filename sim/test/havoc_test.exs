defmodule Spire.HavocTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Choices, Codec, State, TurnStats, Zones}
  alias Spire.Content.BoardGame.Cards

  test "384 actual Havoc plays verify both costs, drawn kinds, eligibility, free payment and cleanup" do
    assert Spire.QueuedPlayFixture.verify("havoc", Cards.Havoc) == 384

    for card <- Cards.Havoc.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end

  defp build(child, draw, hp \\ 10) do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "h" => "BGHavoc",
        "child" => child,
        "t1" => "BGStrike_R",
        "t2" => "BGStrike_R"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e1" => Actor.new(:enemy, hp, hp),
        "e2" => Actor.new(:enemy, 10, 10)
      })
      |> State.put_zones("p", Zones.new(hand: ["h"], draw: draw, known_top: Enum.reverse(draw)))

    {state, catalog}
  end

  test "target choice keeps Havoc being played, then exhausts the free child before finishing its parent" do
    {state, catalog} = build("BGStrike_R", ["child"])
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("h"))
    assert Choices.available(waiting) == ["e1", "e2"]
    assert State.zones!(waiting, "p").playing == ["h"]
    assert State.zones!(waiting, "p").hand == ["child"]
    assert State.zones!(waiting, "p").discard == []
    {done, trace} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e2")
    assert State.actor!(done, "e1").hp == 10
    assert State.actor!(done, "e2").hp == 9
    assert State.actor!(done, "p").energy == 0
    assert State.zones!(done, "p").exhaust == ["child"]
    assert State.zones!(done, "p").discard == ["h"]
    assert State.zones!(done, "p").playing == []
    assert TurnStats.get(done, "p").cards_played == 2
    assert Choices.preview(waiting, "e2") == %{observation: State.observe(done), trace: trace}
  end

  test "a drawn Scry card suspends with both copies playing and retains its forced Exhaust destination" do
    {state, catalog} = build("BGThirdEye", ["t1", "t2", "child"])
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("h"))
    assert Enum.sort(State.zones!(waiting, "p").playing) == ["child", "h"]
    assert State.zones!(waiting, "p").discard == []
    assert State.actor!(waiting, "p").block == 2
    assert Choices.action_tag(waiting) == :choose_scry_discards
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), [])
    assert State.zones!(done, "p").exhaust == ["child"]
    assert State.zones!(done, "p").discard == ["h"]
    assert State.zones!(done, "p").draw == ["t1", "t2"]
    assert State.zones!(done, "p").playing == []
  end
end
