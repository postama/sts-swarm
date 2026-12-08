defmodule Spire.InflameTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, Event, Quantity, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Inflame

  test "80 Python plays verify costs, capped Strength, Power placement and previews" do
    assert Spire.CatalogFixture.verify(Inflame, "inflame") == 80
  end

  test "distinct Power copies each pay and leave hand even when Strength is already capped" do
    for {card, cost} <- [{Inflame.base(), 2}, {Inflame.upgraded(), 1}], strength <- [0, 7, 8] do
      catalog = Catalog.new(Inflame.definitions(), %{"first" => card.key, "second" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6, strength: strength),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["first", "second"]))

      {done, changes} =
        Enum.reduce(["first", "second"], {initial, []}, fn copy, {state, changes} ->
          action = Action.play_card(copy)
          {next, trace} = CardPlay.play(state, catalog, "p", action)

          assert CardPlay.preview(state, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          gain = Enum.find(trace, &(&1.op == :gain_strength))
          assert gain.amount == 1
          {next, changes ++ [gain.change]}
        end)

      assert State.actor!(done, "p").strength == min(8, strength + 2)
      assert Enum.sum(changes) == min(2, 8 - strength)
      assert State.actor!(done, "p").energy == 6 - 2 * cost
      assert State.zones!(done, "p").powers == ["first", "second"]
      assert State.zones!(done, "p").hand == []
      assert State.zones!(done, "p").discard == []
      assert State.zones!(done, "p").exhaust == []
      assert done.reactions.one_shots == []
      assert Reactions.available(done) == []
      # A one-time printed grant needs no dormant Power trigger or synthetic stack.
      assert done.powers == %{}
    end
  end

  test "Inflame's permanent gain survives Flex expiration and changes both later hits" do
    for card <- Inflame.definitions(), strength <- [0, 6, 7, 8] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "flex" => "BGFlex+",
          "inflame" => card.key,
          "attack" => "BGTwin Strike"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3, strength: strength),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["flex", "inflame", "attack"]))

      {boosted, _} = CardPlay.play(initial, catalog, "p", Action.play_card("flex"))
      {boosted, _} = CardPlay.play(boosted, catalog, "p", Action.play_card("inflame"))
      boosted = Codec.decode_state(Codec.encode_state(boosted))
      expected = min(8, strength + 2)
      {attacked, trace} = CardPlay.play(boosted, catalog, "p", Action.play_card("attack", "e"))
      hits = Enum.filter(trace, &(&1.op == :hit))
      assert Enum.map(hits, & &1.hp_lost) == [1 + expected, 1 + expected]
      assert State.actor!(attacked, "e").hp == 100 - 2 * (1 + expected)
      queued = Reactions.record(attacked, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))

      expired =
        Enum.reduce(Reactions.available(queued), queued, fn id, state ->
          {next, _} = Reactions.resolve(state, id)
          next
        end)
        |> Reactions.reset_turn()

      assert State.actor!(expired, "p").strength == expected - min(1, 8 - strength)
      assert State.zones!(expired, "p").powers == ["inflame"]
      assert expired.reactions.one_shots == []
    end
  end
end
