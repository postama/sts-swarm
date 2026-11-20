defmodule Spire.FeelNoPainTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    CardMove,
    Codec,
    Event,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.FeelNoPain
  @fixtures __DIR__ |> Path.join("fixtures/feel_no_pain.json") |> File.read!() |> :json.decode()
  defp change(op, count),
    do: PowerChange.new(op, "p", FeelNoPain.definition(), Quantity.literal(:count, count))

  defp state(block),
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: block),
        "e" => Actor.new(:enemy, 20, 20)
      })

  test "18 Python callback cases verify one stack-scaled Block trigger per Exhaust and cap corrections" do
    assert length(@fixtures["cases"]) == 18

    for example <- @fixtures["cases"] do
      initial =
        state(example["block"]) |> State.put_zones("p", Zones.new(hand: example["sources"]))

      {applied, _} = Program.run(initial, change(:apply_power, example["stacks"]))
      {queued, _} = Program.run(applied, Program.transfer_all("p", :hand, :exhaust))
      assert State.actor!(queued, "p").block == example["block"]
      assert length(Reactions.available(queued)) == length(example["sources"])
      queued = Codec.decode_state(Codec.encode_state(queued))

      done =
        Enum.reduce(Enum.reverse(Reactions.available(queued)), queued, fn id, current ->
          {next, trace} = Reactions.resolve(current, id)

          assert Reactions.preview(current, id) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        end)

      assert State.actor!(done, "p").block == example["after_block"]
      assert State.zones!(done, "p").exhaust == example["exhaust"]
      assert State.zones!(done, "p").hand == []
    end

    rule = change(:apply_power, 2)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    assert Power.mechanics(%{FeelNoPain.definition() | key: "renamed"}) ==
             Power.mechanics(FeelNoPain.definition())
  end

  test "owner scope, discard exclusion and queued stack snapshots persist through removing the Power" do
    {applied, _} =
      Program.run(
        State.put_zones(state(0), "p", Zones.new(hand: ["a", "b"])),
        change(:apply_power, 2)
      )

    other =
      Reactions.record(
        applied,
        Event.new(:card_exhausted, "e", Quantity.literal(:count, 1), "other")
      )

    assert Reactions.available(other) == []

    {discarded, _} =
      CardMove.resolve(other, CardMove.new("p", "a", :hand, :discard, :manual_discard))

    assert Reactions.available(discarded) == []
    {queued, _} = CardMove.resolve(discarded, CardMove.new("p", "a", :discard, :exhaust))
    {removed, _} = Program.run(queued, change(:remove_power, 2))
    assert removed.powers == %{}
    [id] = Reactions.available(removed)
    {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(removed)), id)
    assert State.actor!(done, "p").block == 2
    {later, _} = CardMove.resolve(done, CardMove.new("p", "b", :hand, :exhaust))
    assert Reactions.available(later) == []
    assert State.actor!(later, "p").block == 2
  end
end
