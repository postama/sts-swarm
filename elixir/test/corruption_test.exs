defmodule Spire.CorruptionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  alias Spire.Content.BoardGame.Cards.Corruption

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id, combat: true)
        drain(next)
    end
  end

  test "16 catalog fixtures verify base/upgrade costs and physical Power placement" do
    assert Spire.CatalogFixture.verify(Corruption, "corruption") == 16
    for c <- Corruption.definitions(), do: assert(Cards.fetch!(c.key) == c)
    power = Powers.Corruption.definition()
    assert Powers.fetch!(power.key) == power
    assert {power.max_stacks, power.duration} == {1, :combat}
  end

  test "True Grit's chosen Exhaust and Corruption cleanup produce two deferred draws and Block grants" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "corruption" => "BGCorruption",
        "dark" => "BGDark Embrace",
        "feel" => "BGFeel No Pain",
        "grit" => "BGTrue Grit",
        "filler" => "idle",
        "a" => "idle",
        "b" => "idle",
        "c" => "idle"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["dark", "feel", "corruption", "grit", "filler"],
          draw: ["a", "b", "c"],
          known_top: ["c", "b", "a"]
        )
      )

    {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("dark"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("feel"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("corruption"))
    assert State.actor!(state, "p").energy == 0
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("grit"))
    assert Choices.available(waiting) == [["filler"]]

    {queued, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["filler"], combat: true)

    assert Choices.preview(waiting, ["filler"], combat: true) == %{
             observation: State.observe(queued),
             trace: trace
           }

    assert State.zones!(queued, "p").exhaust == ["filler", "grit"]
    assert State.zones!(queued, "p").hand == []
    assert length(queued.reactions.pending) == 4
    done = drain(queued)
    assert State.zones!(done, "p").hand == ["c", "b"]
    assert State.actor!(done, "p").block == 3
    assert State.actor!(done, "p").energy == 0
    assert State.zones!(done, "p").powers == ["dark", "feel", "corruption"]
    assert done.powers["p"]["BGCorruptionPower"].stacks == 1
  end

  test "held Protect retains normally; Corruption persists and exhausts it only when played next turn" do
    for c <- Corruption.definitions() do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "corruption" => c.key,
          "protect" => "BGProtect",
          "attack" => "BGStrike_R"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["corruption", "protect"], draw: ["attack"], known_top: ["attack"])
        )

      initial = %{initial | die: %Die{initial: 3, face: 3, locked: true}}

      combat =
        Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {ready, _} = Combat.step(combat, {:play, Action.play_card("corruption")})
      {next, _} = Combat.step(ready, :end_turn)
      assert next.turn == 2
      assert State.zones!(next.state, "p").retained == ["protect"]
      assert State.zones!(next.state, "p").powers == ["corruption"]
      assert State.zones!(next.state, "p").exhaust == []
      {done, _} = Combat.step(next, {:play, Action.play_card("protect")})
      assert State.zones!(done.state, "p").exhaust == ["protect"]
      assert State.actor!(done.state, "p").energy == 3
      assert State.actor!(done.state, "p").block == 3
      assert Codec.decode_combat(Codec.encode_combat(done)) == done
    end
  end

  test "repeated applications cap at one; Attacks still pay and a Skill X card has only X zero" do
    power = Powers.Corruption.definition()

    catalog =
      Catalog.new(Cards.definitions(), %{"worship" => "BGWorship", "attack" => "BGBludgeon"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, miracles: 2),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["worship", "attack"]))

    {ready, _} =
      PowerChange.resolve(
        initial,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 4))
      )

    assert ready.powers["p"][power.key].stacks == 1
    assert CardPlay.legal_actions(ready, catalog, "p") == [Action.play_card("worship", nil, 0)]
    {done, _} = CardPlay.play(ready, catalog, "p", Action.play_card("worship", nil, 0))
    assert State.actor!(done, "p").miracles == 3
    assert done.powers["p"][power.key].stacks == 1
    assert State.zones!(done, "p").exhaust == ["worship"]
  end
end
