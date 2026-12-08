defmodule Spire.CurseCardsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.{Injury, Writhe, Clumsy, Regret, Decay, Doubt, Shame, Pain}
  @fixtures __DIR__ |> Path.join("fixtures/curse_cleanup.json") |> File.read!() |> :json.decode()

  defp drain_cleanup(combat) do
    if combat.phase == :discard do
      case Combat.legal_actions(combat) do
        [action | _] ->
          {next, _} = Combat.step(combat, action)
          drain_cleanup(next)

        [] ->
          combat
      end
    else
      combat
    end
  end

  defp assert_snapshot(state, expected) do
    p = State.actor!(state, "p")

    assert {p.hp, p.block, p.weak, p.energy} ==
             {expected["hp"], expected["block"], expected["weak"], expected["energy"]}

    z = State.zones!(state, "p")

    assert {z.hand, z.discard, z.exhaust, z.retained} ==
             {expected["hand"], expected["discard"], expected["exhaust"], expected["retained"]}

    assert state.rng.state == expected["rng_state"]
  end

  test "eight actual curses match Python playability and 576 end-turn cleanup boundaries" do
    modules = [Injury, Writhe, Clumsy, Regret, Decay, Doubt, Shame, Pain]
    definitions = Enum.flat_map(modules, & &1.definitions())
    assert length(@fixtures["cases"]) == 576

    for ex <- @fixtures["cases"] do
      before = ex["before"]
      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
      copies = Map.new(before["hand"], &{&1, if(&1 == ex["key"], do: &1, else: "idle")})
      catalog = Catalog.new(definitions ++ [idle], copies)

      state =
        State.new(%{
          "p" =>
            Actor.new(:player, before["hp"], 10,
              energy: before["energy"],
              block: before["block"],
              weak: before["weak"]
            ),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: before["hand"]))

      state = %{
        state
        | rng: Spire.RNG.new(before["rng_state"]),
          die: %Die{initial: 3, face: 3, locked: true}
      }

      action = Action.play_card(ex["key"])
      assert action in CardPlay.legal_actions(state, catalog, "p") == ex["playable"]

      if ex["playable"] do
        {played, trace} = CardPlay.play(state, catalog, "p", action)
        assert_snapshot(played, ex["played"])

        assert CardPlay.preview(state, catalog, "p", action) == %{
                 observation: State.observe(played),
                 trace: trace
               }
      else
        assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
      end

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      state =
        Reactions.register(
          combat.state,
          "enemy-boundary",
          Trigger.new(:enemy_turn_start, Program.sequence([]))
        )

      combat = %{combat | state: state}
      {queued, trace} = Combat.step(combat, :end_turn)

      assert Combat.preview(combat, :end_turn) == %{
               observation: Combat.observe(queued),
               trace: trace
             }

      done = drain_cleanup(Codec.decode_combat(Codec.encode_combat(queued)))
      assert_snapshot(done.state, ex["after"])
      assert Codec.decode_combat(Codec.encode_combat(done)) == done
    end

    for c <- definitions do
      assert Cards.fetch!(c.key) == c
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "unfamiliar"}) == Card.mechanics(c)
      assert c.upgrade == nil
    end
  end

  test "nested Exhaust reactions keep the existing later-window convention pending clarification" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "clumsy" => "BGClumsy",
        "decay" => "BGDecay",
        "feel" => "BGFeel No Pain"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 40, 40)})
      |> State.put_zones("p", Zones.new(hand: ["feel", "clumsy", "decay"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("feel"))
    state = %{state | die: %Die{initial: 3, face: 3, locked: true}}

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {queued, _} = Combat.step(combat, :end_turn)

    clumsy =
      Enum.find(
        queued.state.reactions.pending,
        &match?(%{body: %Spire.CardMove{card: "clumsy"}}, &1)
      )

    decay = Enum.find(queued.state.reactions.pending, &(&1.id != clumsy.id))
    {exhausted, _} = Combat.step(queued, {:reaction, clumsy.id})
    # New reactions enter a later window in the existing shared scheduler.
    assert Reactions.available(exhausted.state) == [decay.id]
    {hurt_after_exhaust, _} = Combat.step(exhausted, {:reaction, decay.id})
    [block] = Reactions.available(hurt_after_exhaust.state)
    {safe, _} = Combat.step(hurt_after_exhaust, {:reaction, block})
    assert State.actor!(safe.state, "p").hp == 9
    {hurt, _} = Combat.step(queued, {:reaction, decay.id})
    assert State.actor!(hurt.state, "p").hp == 9
    {later, _} = Combat.step(hurt, {:reaction, clumsy.id})
    [block] = Reactions.available(later.state)
    {later, _} = Combat.step(later, {:reaction, block})
    assert State.actor!(later.state, "p").hp == 9
  end
end
