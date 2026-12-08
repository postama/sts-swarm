defmodule Spire.LikeWaterTest do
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
    Stance,
    State,
    Target,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.LikeWater
  @fixtures __DIR__ |> Path.join("fixtures/like_water.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  defp change(stacks, op \\ :apply_power),
    do: PowerChange.new(op, "p", LikeWater.definition(), Quantity.literal(:count, stacks))

  defp initial,
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 40, 40)
      })

  test "108 Python callbacks compare Calm eligibility and Block, with the intentional unbounded-stack correction" do
    assert length(@fixtures["cases"]) == 108

    for example <- @fixtures["cases"] do
      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, block: example["block"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_stance("p", stance(example["stance"]))

      {state, _} = Program.run(state, change(example["stacks"]))
      queued = Reactions.record(state, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))

      done =
        if example["stance"] == "calm" do
          [id] = Reactions.available(queued)
          restored = Codec.decode_state(Codec.encode_state(queued))
          {done, trace} = Reactions.resolve(restored, id)

          assert Reactions.preview(restored, id) == %{
                   observation: State.observe(done),
                   trace: trace
                 }

          done
        else
          assert Reactions.available(queued) == []
          queued
        end

      assert State.actor!(done, "p").block == example["after_block"]
      assert done.powers["p"]["BGLikeWaterPower"].stacks == example["stacks"]
      assert done.rng.state == example["rng_state"]
    end

    assert Power.mechanics(LikeWater.definition()).max_stacks == nil

    assert Power.mechanics(%{LikeWater.definition() | key: "renamed"}) ==
             Power.mechanics(LikeWater.definition())
  end

  test "applications cross the former sentinel while queued callbacks retain their captured count" do
    {state, _} = Program.run(State.put_stance(initial(), "p", :calm), change(999))
    queued = Reactions.record(state, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
    {larger, _} = Program.run(queued, change(2))
    assert larger.powers["p"]["BGLikeWaterPower"].stacks == 1001
    assert Codec.decode_state(Codec.encode_state(larger)) == larger
    [id] = Reactions.available(larger)
    {done, trace} = Reactions.resolve(larger, id)
    assert Enum.find(trace, &(&1.op == :gain_block)).amount == 999
    assert State.actor!(done, "p").block == 20
  end

  test "eligibility and stack amount are captured at the owner's end event, with no late re-check" do
    {state, _} = Program.run(State.put_stance(initial(), "p", :calm), change(2))

    other =
      Reactions.record(state, Event.new(:turn_end, "q", Quantity.literal(:count, 1)))
      |> Reactions.record(Event.new(:enemy_turn_end, "e", Quantity.literal(:count, 1)))

    assert Reactions.available(other) == []
    queued = Reactions.record(other, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
    {removed, _} = Program.run(State.put_stance(queued, "p", :wrath), change(2, :remove_power))
    [id] = Reactions.available(removed)
    {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(removed)), id)
    assert State.actor!(done, "p").block == 2
    assert State.stance!(done, "p") == :wrath
    assert done.powers == %{}
    {not_calm, _} = Program.run(State.put_stance(initial(), "p", :wrath), change(2))

    ineligible =
      Reactions.record(not_calm, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
      |> State.put_stance("p", :calm)

    assert Reactions.available(ineligible) == []
  end

  test "eligible Like Water and hand abilities share a selectable end-turn window before discard" do
    marker =
      Card.new("marker", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        intrinsic: [
          Trigger.new(
            :card_turn_end,
            Effect.lose_block(Target.relative(:self), Quantity.literal(:block, 2))
          )
        ]
      )

    catalog = Catalog.new([marker], %{"marker" => "marker"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
      |> State.put_zones("p", Zones.new(hand: ["marker"]))

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    {combat, _} = Combat.start(combat)
    {state, _} = Program.run(State.put_stance(combat.state, "p", :calm), change(2))

    for {first_op, expected} <- [{:gain_block, 0}, {:lose_block, 2}] do
      {waiting, _} = Combat.step(%{combat | state: state}, :end_turn)
      assert length(Reactions.available(waiting.state)) == 2
      first = Enum.find(waiting.state.reactions.pending, &(&1.body.op == first_op))

      {next, _} =
        Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, first.id})

      [id] = Reactions.available(next.state)
      {done, _} = Combat.step(next, {:reaction, id})
      assert State.actor!(done.state, "p").block == expected
      assert Combat.legal_actions(done) == [{:discard, "marker"}]
    end
  end
end
