defmodule Spire.EnvenomPowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    EnemySelection,
    Poison,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.Envenom

  @fixtures __DIR__
            |> Path.join("fixtures/hit_target_trigger.json")
            |> File.read!()
            |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)
  defp change(n, op \\ :apply_power), do: PowerChange.new(op, "p", Envenom.definition(), count(n))

  test "64 Python Envenom callbacks compare per-hit Poison across single and area targets" do
    assert Powers.fetch!("BoardGame:BGEnvenomPower") == Envenom.definition()

    for example <- @fixtures["cases"] do
      enemies =
        for i <- 0..1,
            into: %{},
            do:
              {"e#{i}", Actor.new(:enemy, example["hp"], example["hp"], block: example["block"])}

      state =
        State.new(Map.put(enemies, "p", Actor.new(:player, 10, 10, energy: 1)), example["seed"])
        |> State.put_zones("p", Zones.new(hand: ["probe"]))

      {state, _} = Program.run(state, change(example["stacks"]))
      targets = if example["area"], do: EnemySelection.all(), else: ["e0"]

      card =
        Card.new(
          "probe",
          Quantity.literal(:energy, 1),
          :attack,
          Program.hits("p", targets, [Quantity.literal(:damage, example["damage"])], count(2))
        )

      {queued, _} =
        CardPlay.play(
          state,
          Catalog.new([card], %{"probe" => "probe"}),
          "p",
          Action.play_card("probe")
        )

      assert queued.poison == %{}

      done =
        Enum.reduce(queued.reactions.pending, queued, fn _, current ->
          [id | _] = Reactions.available(current)
          {next, trace} = Reactions.resolve(Codec.decode_state(Codec.encode_state(current)), id)

          assert Reactions.preview(current, id) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        end)

      for {expected, i} <- Enum.with_index(example["after"]["enemies"]) do
        actual = State.actor!(done, "e#{i}")

        assert {actual.hp, actual.block, Poison.count(done, "e#{i}")} ==
                 {expected["hp"], expected["block"], expected["poison"]}
      end

      assert done.rng.state == example["after"]["rng_state"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
    end

    assert Power.mechanics(%{Envenom.definition() | key: "unfamiliar"}) ==
             Power.mechanics(Envenom.definition())

    assert Codec.decode_rule(Codec.encode_rule(change(2))) == change(2)
  end

  test "each queued recipient preserves its captured stacks through reapplication and removal" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "a" => Actor.new(:enemy, 10, 10),
        "b" => Actor.new(:enemy, 10, 10)
      })

    {state, _} = Program.run(state, change(1))

    {queued, _} =
      Program.run(state, Program.hits("p", ["a", "b"], [Quantity.literal(:damage, 0)]))

    {queued, _} = Program.run(queued, change(2))
    assert queued.powers["p"]["BoardGame:BGEnvenomPower"].stacks == 3
    {queued, _} = Program.run(queued, change(3, :remove_power))

    done =
      Enum.reduce(1..2, queued, fn _, current ->
        [id | _] = Reactions.available(current)
        {next, _} = Reactions.resolve(current, id)
        next
      end)

    assert done.poison == %{"a" => 1, "b" => 1}
    {done, _} = Program.run(done, Program.hits("p", ["a"], [Quantity.literal(:damage, 1)]))
    assert Reactions.available(done) == []
  end
end
