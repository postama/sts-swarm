defmodule Spire.OrbsTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Choices, Codec, Orbs, Program, Quantity, State, Zones}

  defp state(orbs, slots \\ 3) do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, orbs: orbs, orb_slots: slots),
      "a" => Actor.new(:enemy, 10, 10, block: 1, vulnerable: 1),
      "b" => Actor.new(:enemy, 10, 10)
    })
    |> State.put_zones("p", Zones.new(powers: ["power"]))
  end

  test "Evoke removes one selected Orb and chooses a target independently for each repetition" do
    initial = state([:lightning, :dark])
    rule = Orbs.evoke("p", Quantity.literal(:count, 2))
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    {choose_orb, _} = Program.run(initial, rule)
    assert choose_orb.pending_choice.candidates == [0, 1]
    assert Codec.decode_state(Codec.encode_state(choose_orb)) == choose_orb

    {first, _} = Choices.resolve(choose_orb, 0)
    assert State.actor!(first, "p").orbs == [:lightning]
    {second, _} = Choices.resolve(first, "a")
    {done, _} = Choices.resolve(second, "b")
    assert State.actor!(done, "a").hp == 7
    assert State.actor!(done, "a").vulnerable == 1
    assert State.actor!(done, "b").hp == 6
    assert done.pending_choice == nil
  end

  test "empty and zero-count Evokes are no-ops, and Frost grants ordinary Block" do
    for {orbs, times} <- [{[], 2}, {[:frost], 0}, {[:frost], 2}] do
      initial = state(orbs)
      {done, _} = Program.run(initial, Orbs.evoke("p", Quantity.literal(:count, times)))
      expected = if orbs == [:frost] and times == 2, do: 2, else: 0
      assert State.actor!(done, "p").block == expected
      assert done.pending_choice == nil
    end
  end
end
