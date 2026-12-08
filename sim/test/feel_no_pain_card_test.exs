defmodule Spire.FeelNoPainCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.FeelNoPain

  test "16 actual Python plays verify cost upgrade, Power placement, previews and exchange" do
    assert Spire.CatalogFixture.verify(FeelNoPain, "feel_no_pain_card") == 16
  end

  test "physical copies stack the same ability and the upgraded card can be played at zero Energy" do
    for {card, cost} <- [{FeelNoPain.base(), 1}, {FeelNoPain.upgraded(), 0}] do
      catalog = Catalog.new(FeelNoPain.definitions(), %{"a" => card.key, "b" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2 * cost),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

      done =
        Enum.reduce(["a", "b"], state, fn copy, current ->
          {next, _} = CardPlay.play(current, catalog, "p", Action.play_card(copy))
          next
        end)

      assert done.powers["p"]["Feel No Pain"].stacks == 2
      assert State.zones!(done, "p").powers == ["a", "b"]
      assert State.actor!(done, "p").energy == 0
      assert State.actor!(done, "p").block == 0
      assert Reactions.available(done) == []
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "Fiend Fire completes before Feel No Pain, Sentinel and Dark Embrace; later Body Slam uses gained Block" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for {card, cost} <- [{FeelNoPain.base(), 1}, {FeelNoPain.upgraded(), 0}] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle], %{
          "feel" => card.key,
          "dark" => "BGDark Embrace",
          "fiend" => "BGFiend Fire",
          "sentinel" => "BGSentinel",
          "held" => "idle",
          "slam" => "BGBody Slam",
          "a" => "idle",
          "b" => "idle"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 5),
          "e" => Actor.new(:enemy, 50, 50)
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["feel", "dark", "fiend", "sentinel", "held"],
            draw: ["a", "b", "slam"],
            known_top: ["slam", "b", "a"]
          )
        )

      {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("feel"))
      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("fiend", "e"))
      assert State.actor!(queued, "p").block == 0
      assert State.actor!(queued, "e").hp == 48
      assert State.zones!(queued, "p").exhaust == ["sentinel", "held", "fiend"]
      assert State.zones!(queued, "p").hand == []
      assert length(queued.reactions.pending) == 7

      assert CardPlay.preview(state, catalog, "p", Action.play_card("fiend", "e")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      ready = drain(Codec.decode_state(Codec.encode_state(queued)), catalog)
      assert State.actor!(ready, "p").block == 3
      assert State.actor!(ready, "p").energy == 3 - cost
      assert State.zones!(ready, "p").hand == ["slam", "b", "a"]
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("slam", "e"))
      hit = Enum.find(trace, &(&1.op == :hit))
      assert {hit.base_amount, hit.hp_lost} == {3, 3}
      assert State.actor!(done, "e").hp == 45
      assert State.actor!(done, "p").block == 3
      assert State.actor!(done, "p").energy == 2 - cost
    end
  end

  defp drain(state, catalog) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id, catalog: catalog)
        drain(next, catalog)
    end
  end
end
