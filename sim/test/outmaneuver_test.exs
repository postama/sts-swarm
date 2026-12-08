defmodule Spire.OutmaneuverTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.Outmaneuver
  @fixtures __DIR__ |> Path.join("fixtures/outmaneuver.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "12 Python scenarios verify Retain snapshots, conditional Energy and the cap" do
    assert length(@fixtures["cases"]) == 12

    for example <- @fixtures["cases"] do
      key = example["key"]
      catalog = Catalog.new(Outmaneuver.definitions(), %{key => key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: [key], retained: if(example["retained"], do: [key], else: []))
        )

      {next, trace} = CardPlay.play(initial, catalog, "p", Action.play_card(key))
      assert State.actor!(next, "p").energy == example["after_energy"]
      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").discard == example["discard"]
      assert State.zones!(next, "p").retained == example["retained_indices"]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card(key)) == %{
               observation: State.observe(next),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(next)) == next
      {redrawn, _} = Resolver.resolve(next, Effect.draw("p", Quantity.literal(:count, 1)))
      {replayed, _} = CardPlay.play(redrawn, catalog, "p", Action.play_card(key))
      assert State.actor!(replayed, "p").energy == example["after_energy"]
    end

    for c <- Outmaneuver.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "real combat Retain carries the copy into the next turn and activates its reward" do
    for {key, energy} <- [{"BGOutmaneuver", 5}, {"BGOutmaneuver+", 6}] do
      catalog =
        Catalog.new(Outmaneuver.definitions() ++ [idle()], %{
          "copy" => key,
          "a" => "idle",
          "b" => "idle"
        })

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
        |> State.put_zones("p", Zones.new(hand: ["copy"], draw: ["a", "b"]))

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      assert State.zones!(combat.state, "p").retained == []
      {ending, _} = Combat.step(combat, :end_turn)
      {next_turn, _} = Combat.step(ending, {:discard, "b"})
      assert State.zones!(next_turn.state, "p").retained == ["copy"]

      {done, _} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(next_turn)),
          {:play, Action.play_card("copy")}
        )

      assert State.actor!(done.state, "p").energy == energy
      assert State.zones!(done.state, "p").retained == []
    end
  end
end
