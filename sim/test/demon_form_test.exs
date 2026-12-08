defmodule Spire.DemonFormTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Effect,
    Event,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.DemonForm
  @fixtures __DIR__ |> Path.join("fixtures/demon_form.json") |> File.read!() |> :json.decode()

  defp apply_power(state, stacks) do
    {next, _} =
      Program.run(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          DemonForm.definition(),
          Quantity.literal(:count, stacks)
        )
      )

    next
  end

  test "12 Python sequences compare capped Strength and persistence over three rounds" do
    assert length(@fixtures["cases"]) == 12

    for example <- @fixtures["cases"] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 20, 20, strength: example["strength"]),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new())

      combat =
        Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])},
          hand_size: 1
        )

      {combat, _} = Combat.start(combat)
      combat = %{combat | state: apply_power(combat.state, example["stacks"])}

      Enum.reduce(example["checkpoints"], combat, fn expected, current ->
        {waiting, _} = Combat.step(current, :end_turn)
        [id] = Reactions.available(waiting.state)

        assert State.actor!(waiting.state, "p").strength ==
                 State.actor!(current.state, "p").strength

        {next, trace} =
          Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})

        assert Combat.preview(waiting, {:reaction, id}) == %{
                 observation: Combat.observe(next),
                 trace: trace
               }

        actor = State.actor!(next.state, "p")
        assert {actor.strength, actor.energy} == {expected["strength"], expected["energy"]}
        assert next.state.powers["p"]["Demon Form"].stacks == expected["stacks"]
        assert next.phase == :play
        next
      end)
    end
  end

  test "opening draw abilities resolve before Demon Form's start window, correcting Python timing" do
    own = Target.relative(:self)

    probe =
      Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        intrinsic: [
          Trigger.new(
            :card_drawn,
            Effect.gain_block(own, Quantity.as(:block, Quantity.resource(own, :strength)))
          )
        ]
      )

    catalog = Catalog.new([probe], %{"probe" => "probe"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 20, 20, strength: 2),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new())

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    {combat, _} = Combat.start(combat)

    state =
      apply_power(combat.state, 1)
      |> State.put_zones("p", Zones.new(draw: ["probe"], known_top: ["probe"]))

    state = Spire.CardAbilities.sync(state, catalog, "p")
    {drawing, _} = Combat.step(%{combat | state: state}, :end_turn)
    assert State.actor!(drawing.state, "p").strength == 2
    [id] = Reactions.available(drawing.state)
    {drawn, _} = Combat.step(drawing, {:reaction, id})
    assert State.actor!(drawn.state, "p").block == 2
    assert State.actor!(drawn.state, "p").strength == 2
    assert drawn.state.die.locked
    [id] = Reactions.available(drawn.state)
    {ready, _} = Combat.step(Codec.decode_combat(Codec.encode_combat(drawn)), {:reaction, id})

    assert {State.actor!(ready.state, "p").strength, State.actor!(ready.state, "p").block} ==
             {3, 2}

    assert State.zones!(ready.state, "p").hand == ["probe"]
    assert ready.phase == :play
  end

  test "only the owner's Player Turn triggers and cap-limited gains report actual change" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 20, 20, strength: 7),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> apply_power(3)

    other = Reactions.record(state, Event.new(:turn_start, "e", Quantity.literal(:count, 1)))
    assert Reactions.available(other) == []
    queued = Reactions.record(other, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
    [id] = Reactions.available(queued)
    {done, trace} = Reactions.resolve(queued, id)
    gain = Enum.find(trace, &(&1.op == :gain_strength))
    assert {gain.amount, gain.change} == {3, 1}
    assert State.actor!(done, "p").strength == 8

    assert Power.mechanics(%{DemonForm.definition() | key: "renamed"}) ==
             Power.mechanics(DemonForm.definition())
  end
end
