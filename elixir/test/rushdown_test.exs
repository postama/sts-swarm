defmodule Spire.RushdownTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Stance,
    StanceChange,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.Rushdown
  @fixtures __DIR__ |> Path.join("fixtures/rushdown.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  defp change(op, stacks),
    do: PowerChange.new(op, "p", Rushdown.definition(), Quantity.literal(:count, stacks))

  defp initial do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: 3),
      "q" => Actor.new(:player, 10, 10),
      "e" => Actor.new(:enemy, 40, 40)
    })
    |> State.put_zones(
      "p",
      Zones.new(draw: ["a", "b", "c", "d", "e"], known_top: ["e", "d", "c", "b", "a"])
    )
  end

  test "36 Python callback sequences compare stack-scaled draws, ignored re-entry and a once-per-turn limit" do
    assert length(@fixtures["cases"]) == 36

    for example <- @fixtures["cases"] do
      state =
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 40, 40)},
          example["seed"]
        )
        |> State.put_stance("p", stance(example["initial"]))
        |> State.put_zones(
          "p",
          Zones.new(
            draw: ["a", "b", "c", "d", "e"],
            known_top: ["e", "d", "c", "b", "a"],
            draw_blocked: example["blocked"]
          )
        )

      {state, _} = Program.run(state, change(:apply_power, example["stacks"]))

      Enum.reduce(example["checkpoints"], state, fn expected, before ->
        {queued, _} = Program.run(before, StanceChange.new("p", stance(expected["requested"])))
        after_draw = drain(Codec.decode_state(Codec.encode_state(queued)))
        assert State.stance!(after_draw, "p") == stance(expected["stance"])
        assert State.actor!(after_draw, "p").energy == expected["energy"]
        assert State.zones!(after_draw, "p").hand == expected["hand"]
        assert State.zones!(after_draw, "p").draw == expected["draw"]
        assert after_draw.rng.state == expected["rng_state"]
        after_draw
      end)
    end

    rule = change(:apply_power, 2)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    assert Power.mechanics(%{Rushdown.definition() | key: "renamed"}) ==
             Power.mechanics(Rushdown.definition())
  end

  test "only the owner queues draws; adding stacks cannot refresh a used trigger and queued draws keep their old amount" do
    {state, _} = Program.run(initial(), change(:apply_power, 2))
    {state, _} = Program.run(state, StanceChange.new("q", :wrath))
    assert Reactions.available(state) == []
    {queued, _} = Program.run(state, StanceChange.new("p", :wrath))
    assert State.zones!(queued, "p").hand == []
    {stacked, _} = Program.run(queued, change(:apply_power, 1))
    ready = drain(stacked)
    assert State.zones!(ready, "p").hand == ["e", "d"]

    {ready, _} =
      Program.run(
        ready,
        Program.sequence([StanceChange.new("p", :calm), StanceChange.new("p", :wrath)])
      )

    assert Reactions.available(ready) == []
    reset = Reactions.reset_turn(ready)

    {queued, _} =
      Program.run(
        reset,
        Program.sequence([StanceChange.new("p", :calm), StanceChange.new("p", :wrath)])
      )

    done = drain(queued)
    assert State.zones!(done, "p").hand == ["e", "d", "c", "b", "a"]
    assert done.powers["p"]["BGRushdownPower"].stacks == 3
  end

  test "eligibility is captured at Wrath entry and queued draws survive later Calm entry and Power removal" do
    {state, _} = Program.run(initial(), change(:apply_power, 2))

    {queued, _} =
      Program.run(
        state,
        Program.sequence([StanceChange.new("p", :wrath), StanceChange.new("p", :calm)])
      )

    assert State.stance!(queued, "p") == :calm
    assert length(Reactions.available(queued)) == 1
    {removed, _} = Program.run(queued, change(:remove_power, 2))
    [id] = Reactions.available(removed)
    restored = Codec.decode_state(Codec.encode_state(removed))
    {done, trace} = Reactions.resolve(restored, id)
    assert Reactions.preview(restored, id) == %{observation: State.observe(done), trace: trace}
    assert State.zones!(done, "p").hand == ["e", "d"]
    assert State.stance!(done, "p") == :calm
    assert done.powers == %{}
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
