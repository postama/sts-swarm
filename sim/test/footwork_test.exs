defmodule Spire.FootworkTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, Combat, Power, Program, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Cards.Footwork

  defp state(energy) do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: energy),
      "e" => Actor.new(:enemy, 100, 100)
    })
  end

  defp finish_discards(combat) do
    case Combat.legal_actions(combat) do
      [{:discard, _} = action | _] ->
        {next, _} = Combat.step(combat, action)
        finish_discards(next)

      _ ->
        combat
    end
  end

  test "16 actual Python plays verify cost, persistent application, piles, and exact preview" do
    assert Spire.CatalogFixture.verify(Footwork, "footwork") == 16
    for card <- Footwork.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "two physical copies stack and persist through later turns" do
    for card <- Footwork.definitions() do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "a" => card.key,
          "b" => card.key,
          "defend" => "BGDefend_G"
        })

      initial = state(6) |> State.put_zones("p", Zones.new(hand: ["a", "b", "defend"]))
      {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("a"))
      {ready, _} = CardPlay.play(one, catalog, "p", Action.play_card("b"))
      assert State.actor!(ready, "p").energy == 2
      assert State.zones!(ready, "p").powers == ["a", "b"]
      assert Power.card_block_bonus(ready, "p") == 2
      {blocked, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("defend"))
      assert State.actor!(blocked, "p").block == 3

      assert CardPlay.preview(ready, catalog, "p", Action.play_card("defend")) == %{
               observation: State.observe(blocked),
               trace: trace
             }

      combat =
        Combat.new(blocked, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {started, _} = Combat.start(combat)
      {next, _} = Combat.step(started, :end_turn)
      next = finish_discards(next)
      assert next.phase == :play
      assert Power.card_block_bonus(next.state, "p") == 2
      assert State.zones!(next.state, "p").powers == ["a", "b"]
      assert Codec.decode_combat(Codec.encode_combat(next)) == next
    end
  end

  test "cost two is required and only the upgrade has printed Retain" do
    for card <- Footwork.definitions() do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "card" => card.key,
          "hidden-a" => "BGStrike_R",
          "hidden-b" => "BGStrike_R"
        })

      initial =
        state(1)
        |> State.put_zones("p", Zones.new(hand: ["card"], draw: ["hidden-a", "hidden-b"]))

      refute Action.play_card("card") in CardPlay.legal_actions(initial, catalog, "p")

      combat =
        Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {started, _} = Combat.start(combat)
      {next, _} = Combat.step(started, :end_turn)
      next = finish_discards(next)
      assert "card" in State.zones!(next.state, "p").hand == card.retain
      assert "card" in State.zones!(next.state, "p").discard == not card.retain
      assert Power.card_block_bonus(next.state, "p") == 0
    end

    refute Footwork.base().retain
    assert Footwork.upgraded().retain
  end
end
