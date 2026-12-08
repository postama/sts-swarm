defmodule Spire.MentalFortressTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Stance,
    StanceChange,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.{MentalFortress, Rushdown}

  @fixtures __DIR__
            |> Path.join("fixtures/mental_fortress.json")
            |> File.read!()
            |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  defp change(op, stacks),
    do: PowerChange.new(op, "p", MentalFortress.definition(), Quantity.literal(:count, stacks))

  defp state(block \\ 0),
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: block, energy: 3),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 40, 40)
      })

  test "54 Python callback sequences compare every stance, repeated entries, stack scaling and Block cap corrections" do
    assert length(@fixtures["cases"]) == 54

    for example <- @fixtures["cases"] do
      initial =
        State.new(state(example["block"]).actors, example["seed"])
        |> State.put_stance("p", stance(example["initial"]))

      {initial, _} = Program.run(initial, change(:apply_power, example["stacks"]))

      Enum.reduce(example["checkpoints"], initial, fn expected, before ->
        {queued, _} = Program.run(before, StanceChange.new("p", stance(expected["requested"])))
        after_block = drain(Codec.decode_state(Codec.encode_state(queued)))
        assert State.stance!(after_block, "p") == stance(expected["stance"])
        assert State.actor!(after_block, "p").block == expected["block"]
        assert State.actor!(after_block, "p").energy == expected["energy"]
        assert after_block.rng.state == expected["rng_state"]
        after_block
      end)
    end

    assert Codec.decode_rule(Codec.encode_rule(change(:apply_power, 2))) ==
             change(:apply_power, 2)

    assert Power.mechanics(%{MentalFortress.definition() | key: "renamed"}) ==
             Power.mechanics(MentalFortress.definition())
  end

  test "owner-only changes queue unlimited captured Block grants that survive stacking and removal" do
    {initial, _} = Program.run(state(), change(:apply_power, 2))
    {initial, _} = Program.run(initial, StanceChange.new("q", :wrath))
    assert Reactions.available(initial) == []

    {queued, _} =
      Program.run(
        initial,
        Program.sequence([
          StanceChange.new("p", :calm),
          StanceChange.new("p", :wrath),
          StanceChange.new("p", :wrath)
        ])
      )

    assert State.actor!(queued, "p").block == 0
    assert length(queued.reactions.pending) == 2
    {queued, _} = Program.run(queued, change(:apply_power, 3))
    {removed, _} = Program.run(queued, change(:remove_power, 5))
    done = drain(removed)
    assert State.actor!(done, "p").block == 4
    assert done.powers == %{}
    {done, _} = Program.run(done, StanceChange.new("p", :neutral))
    assert Reactions.available(done) == []

    {initial, _} = Program.run(state(19), change(:apply_power, 3))

    initial =
      Reactions.register(
        initial,
        "actual-block",
        Trigger.new(
          :block_gained,
          Effect.gain_strength("p", Quantity.literal(:strength, 1)),
          actor: "p"
        )
      )

    {queued, _} =
      Program.run(
        initial,
        Program.sequence([StanceChange.new("p", :calm), StanceChange.new("p", :wrath)])
      )

    done = drain(queued)
    assert State.actor!(done, "p").block == 20
    assert State.actor!(done, "p").strength == 1
  end

  test "Mental Fortress and Rushdown share the Wrath-entry window and allow either reaction order" do
    initial = State.put_zones(state(), "p", Zones.new(draw: ["a", "b"], known_top: ["b", "a"]))

    {initial, _} =
      Program.run(
        initial,
        Program.sequence([
          change(:apply_power, 2),
          PowerChange.new(:apply_power, "p", Rushdown.definition(), Quantity.literal(:count, 2))
        ])
      )

    {queued, _} = Program.run(initial, StanceChange.new("p", :wrath))
    available = Reactions.available(queued)
    assert length(available) == 2

    results =
      for order <- [available, Enum.reverse(available)] do
        Enum.reduce(order, Codec.decode_state(Codec.encode_state(queued)), fn id, before ->
          {after_reaction, trace} = Reactions.resolve(before, id)

          assert Reactions.preview(before, id) == %{
                   observation: State.observe(after_reaction),
                   trace: trace
                 }

          after_reaction
        end)
      end

    assert hd(results) == List.last(results)
    assert State.actor!(hd(results), "p").block == 2
    assert State.zones!(hd(results), "p").hand == ["b", "a"]

    {again, _} =
      Program.run(
        hd(results),
        Program.sequence([StanceChange.new("p", :calm), StanceChange.new("p", :wrath)])
      )

    assert length(again.reactions.pending) == 2
    done = drain(again)
    assert State.actor!(done, "p").block == 6
    assert State.zones!(done, "p").hand == ["b", "a"]
  end

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id)
        drain(next)
    end
  end
end
