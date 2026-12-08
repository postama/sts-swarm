defmodule Spire.TacticianTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardAbilities,
    CardMove,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Tactician
  @fixtures __DIR__ |> Path.join("fixtures/tactician.json") |> File.read!() |> :json.decode()
  defp state(zones, energy),
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: energy),
        "e" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", zones)

  test "eight manual-discard outcomes match Python self-Exhaust, Energy and its cap" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(Tactician.definitions() ++ [idle], %{key => key, "idle" => "idle"})

      initial =
        state(Zones.new(hand: [key, "idle"], retained: [key]), example["energy"])
        |> CardAbilities.sync(catalog, "p")

      refute Enum.any?(CardPlay.legal_actions(initial, catalog, "p"), &(&1.copy == key))

      {queued, _} =
        CardMove.resolve(initial, CardMove.new("p", key, :hand, :discard, :manual_discard))

      [id] = Reactions.available(queued)
      assert State.zones!(queued, "p").discard == [key]
      {resolved, trace} = Reactions.resolve(queued, id)

      assert Reactions.preview(queued, id) == %{
               observation: State.observe(resolved),
               trace: trace
             }

      assert State.actor!(resolved, "p").energy == example["after_energy"]
      assert State.zones!(resolved, "p").hand == example["hand"]
      assert State.zones!(resolved, "p").discard == example["discard"]
      assert State.zones!(resolved, "p").exhaust == example["exhaust"]
      assert State.zones!(resolved, "p").retained == []
      assert Codec.decode_state(Codec.encode_state(queued)) == queued
      c = Cards.fetch!(key)
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "only the discarded physical copy responds and a stale discard location does not crash" do
    catalog = Catalog.new(Tactician.definitions(), %{"a" => "BGTactician", "b" => "BGTactician"})
    initial = state(Zones.new(hand: ["a", "b"]), 0) |> CardAbilities.sync(catalog, "p")

    {queued, _} =
      CardMove.resolve(initial, CardMove.new("p", "a", :hand, :discard, :manual_discard))

    [id] = Reactions.available(queued)
    {moved, _} = CardMove.resolve(queued, CardMove.new("p", "a", :discard, :hand))
    {resolved, _} = Reactions.resolve(moved, id)
    assert State.actor!(resolved, "p").energy == 2
    assert State.zones!(resolved, "p").hand == ["b", "a"]
    assert State.zones!(resolved, "p").exhaust == []

    for {destination, reason} <- [{:discard, :end_turn}, {:exhaust, :effect}] do
      {next, _} = CardMove.resolve(initial, CardMove.new("p", "a", :hand, destination, reason))
      assert next.reactions.pending == []
    end
  end

  test "Survivor discarding Tactician activates Dark Embrace through its self-Exhaust" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "embrace" => "BGDark Embrace",
        "survivor" => "BGSurvivor",
        "tactician" => "BGTactician"
      })

    initial = state(Zones.new(hand: ["embrace", "survivor", "tactician"]), 3)
    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("embrace"))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("survivor"))
    {queued, _} = Choices.resolve(waiting, ["tactician"])
    [id] = Reactions.available(queued)
    {exhausted, trace} = Reactions.resolve(queued, id)
    assert Enum.map(trace, & &1.op) == [:reaction_resolved, :move_card, :gain_energy]
    assert State.actor!(exhausted, "p").energy == 2
    assert State.zones!(exhausted, "p").exhaust == ["tactician"]
    [id] = Reactions.available(exhausted)
    {drawn, _} = Reactions.resolve(exhausted, id)
    assert State.zones!(drawn, "p").hand == ["survivor"]
    assert State.zones!(drawn, "p").powers == ["embrace"]
  end
end
