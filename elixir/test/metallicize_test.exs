defmodule Spire.MetallicizeTest do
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

  alias Spire.Content.BoardGame.Powers.Metallicize
  @fixtures __DIR__ |> Path.join("fixtures/metallicize.json") |> File.read!() |> :json.decode()

  defp apply_power(state, stacks) do
    {next, _} =
      Program.run(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Metallicize.definition(),
          Quantity.literal(:count, stacks)
        )
      )

    next
  end

  test "nine Python sequences compare persistent protection and resets across two full turns" do
    assert length(@fixtures["cases"]) == 9

    for example <- @fixtures["cases"] do
      state =
        State.new(%{"p" => Actor.new(:player, 20, 20), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new())

      enemy =
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 3)
        ])

      combat = Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => enemy}, hand_size: 1)
      {combat, _} = Combat.start(combat)
      state = apply_power(combat.state, example["stacks"])
      state = State.put_actor(state, "p", %{State.actor!(state, "p") | block: example["block"]})

      Enum.reduce(example["checkpoints"], %{combat | state: state}, fn expected, current ->
        {waiting, trace} = Combat.step(current, :end_turn)
        assert State.actor!(waiting.state, "p").hp == State.actor!(current.state, "p").hp

        assert Combat.preview(current, :end_turn) == %{
                 observation: Combat.observe(waiting),
                 trace: trace
               }

        [id] = Reactions.available(waiting.state)

        {next, _} =
          Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})

        assert next.phase == :play
        player = State.actor!(next.state, "p")

        assert {player.hp, player.block, player.energy} ==
                 {expected["hp"], expected["block"], expected["energy"]}

        assert next.state.powers["p"]["Metallicize"].stacks == expected["stacks"]
        next
      end)
    end
  end

  test "Metallicize shares selectable end-turn order with hand abilities before discard" do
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
      State.new(%{"p" => Actor.new(:player, 20, 20), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["marker"]))

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    {combat, _} = Combat.start(combat)
    combat = %{combat | state: apply_power(combat.state, 1)}

    for {first_op, expected} <- [{:gain_block, 0}, {:lose_block, 1}] do
      {waiting, _} = Combat.step(combat, :end_turn)
      assert length(Reactions.available(waiting.state)) == 2
      first = Enum.find(waiting.state.reactions.pending, &(&1.body.op == first_op))
      {next, _} = Combat.step(waiting, {:reaction, first.id})
      [id] = Reactions.available(next.state)
      {done, _} = Combat.step(next, {:reaction, id})
      assert State.actor!(done.state, "p").block == expected
      assert Combat.legal_actions(done) == [{:discard, "marker"}]
    end
  end

  test "gains use the ordinary cap and enemy turns do not trigger the player's ability" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 20, 20, block: 19),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> apply_power(3)

    enemy = Reactions.record(state, Event.new(:enemy_turn_end, "e", Quantity.literal(:count, 1)))
    assert Reactions.available(enemy) == []
    queued = Reactions.record(enemy, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
    [id] = Reactions.available(queued)
    {done, trace} = Reactions.resolve(queued, id)
    gain = Enum.find(trace, &(&1.op == :gain_block))
    assert {gain.amount, gain.block_gained} == {3, 1}
    assert State.actor!(done, "p").block == 20

    assert Power.mechanics(%{Metallicize.definition() | key: "renamed"}) ==
             Power.mechanics(Metallicize.definition())
  end
end
