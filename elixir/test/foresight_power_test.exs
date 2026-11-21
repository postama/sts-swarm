defmodule Spire.ForesightPowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Choices,
    Codec,
    Combat,
    Die,
    Event,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.{DemonForm, Foresight}

  @fixtures __DIR__
            |> Path.join("fixtures/foresight_power.json")
            |> File.read!()
            |> :json.decode()
  defp change(n, op \\ :apply_power),
    do: PowerChange.new(op, "p", Foresight.definition(), Quantity.literal(:count, n))

  defp state(zones, seed \\ 42),
    do:
      State.new(
        %{
          "p" => Actor.new(:player, 10, 10),
          "q" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 40, 40)
        },
        seed
      )
      |> State.put_zones("p", zones)

  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp snapshot(state, expected) do
    zones = State.zones!(state, "p")

    assert {zones.hand, zones.draw, zones.discard} ==
             {expected["hand"], expected["draw"], expected["discard"]}

    assert if(state.pending_choice, do: state.pending_choice.candidates, else: []) ==
             expected["revealed"]

    assert (get_in(state.powers, ["p", "BGForesightPower", :stacks]) || 0) == expected["stacks"]
    assert state.rng.state == expected["rng_state"]
    assert TurnStats.get(state, "p").cards_drawn == 0
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "48 actual Python callbacks compare stack-scaled reveal, clamping, empty piles and every subset" do
    assert Powers.fetch!("BGForesightPower") == Foresight.definition()

    for example <- @fixtures["cases"] do
      initial =
        state(Zones.new(hand: ["held"], draw: example["draw"], discard: ["old"]), example["seed"])

      {initial, _} = Program.run(initial, change(example["stacks"]))
      assert initial.pending_choice == nil
      assert Reactions.available(initial) == []

      queued =
        Reactions.record(
          initial,
          Event.new(:turn_start_before_draw, "p", Quantity.literal(:count, 1))
        )

      waiting =
        case Reactions.available(queued) do
          [] ->
            queued

          [id] ->
            {next, _} = Reactions.resolve(queued, id)
            next
        end

      snapshot(waiting, example["waiting"])
      assert Choices.available(waiting) == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        {done, trace} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), result["selected"])

        assert Choices.preview(waiting, result["selected"]) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        snapshot(done, result["after"])
      end
    end

    assert Power.mechanics(%{Foresight.definition() | key: "renamed"}) ==
             Power.mechanics(Foresight.definition())

    assert Codec.decode_rule(Codec.encode_rule(change(3))) == change(3)
  end

  test "owner and timing are explicit; queued stack counts survive later additions or complete removal" do
    initial = state(Zones.new(draw: ["a", "b", "c", "d", "e"]))
    {initial, _} = Program.run(initial, change(3))

    for {event, actor} <- [
          {:turn_start, "p"},
          {:turn_start_before_draw, "q"},
          {:turn_start_before_draw, "e"}
        ] do
      ignored = Reactions.record(initial, Event.new(event, actor, Quantity.literal(:count, 1)))
      assert Reactions.available(ignored) == []
    end

    queued =
      Reactions.record(
        initial,
        Event.new(:turn_start_before_draw, "p", Quantity.literal(:count, 1))
      )

    [id] = Reactions.available(queued)

    for rule <- [change(2), change(3, :remove_power)] do
      {changed, _} = Program.run(queued, rule)
      {looked, _} = Reactions.resolve(changed, id)
      assert looked.pending_choice.candidates == ["e", "d", "c"]
      {done, _} = Choices.resolve(looked, [])
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "Foresight inspects before normal draw and die; ordinary Demon Form remains after them" do
    keep =
      Card.new("keep", Quantity.literal(:energy, 0), :skill, Program.sequence([]), retain: true)

    catalog =
      Catalog.new([keep, idle()], %{"held" => "keep", "a" => "idle", "b" => "idle", "c" => "idle"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)}, 42)
      |> State.put_zones("p", Zones.new(hand: ["held"], draw: ["a", "b", "c"]))

    {initial, _} =
      Program.run(
        initial,
        Program.sequence([
          change(2),
          PowerChange.new(:apply_power, "p", DemonForm.definition(), Quantity.literal(:count, 1))
        ])
      )

    initial = %{initial | die: %Die{initial: 4, face: 4, locked: true}}

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 2
      )

    {before, _} = Combat.step(combat, :end_turn)
    assert before.phase == :draw
    assert State.actor!(before.state, "p").strength == 0
    assert before.state.die.face == nil
    assert State.zones!(before.state, "p").hand == ["held"]
    [id] = Reactions.available(before.state)
    assert Combat.preview(before, {:reaction, id}).status == :requires_chance
    {choosing, _} = Combat.step(before, {:reaction, id})
    assert choosing.state.pending_choice.candidates == ["c", "b"]
    choosing = Codec.decode_combat(Codec.encode_combat(choosing))
    preview = Combat.preview(choosing, {:choose_scry_discards, ["b"]})
    assert preview.status == :requires_chance
    assert preview.blocked_effect.op == :draw
    assert preview.observation.state.zones["p"].hand == ["held", "c"]
    {after_draw, _} = Combat.step(choosing, {:choose_scry_discards, ["b"]})
    assert after_draw.state.die.locked
    assert State.zones!(after_draw.state, "p").hand == ["held", "c", "a"]
    assert State.actor!(after_draw.state, "p").strength == 0
    [demon] = Reactions.available(after_draw.state)
    {ready, _} = Combat.step(after_draw, {:reaction, demon})
    assert State.actor!(ready.state, "p").strength == 1
  end
end
