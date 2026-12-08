defmodule Spire.DexterityTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Effect, Power, PowerChange, Program, Quantity, State}
  alias Spire.Content.BoardGame.Powers
  alias Powers.Dexterity
  @fixtures __DIR__ |> Path.join("fixtures/dexterity.json") |> File.read!() |> :json.decode()

  defp state(seed),
    do: State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)}, seed)

  defp change(amount, op \\ :apply_power),
    do: PowerChange.new(op, "p", Dexterity.definition(), Quantity.literal(:count, amount))

  test "32 actual Python applications preserve live passive bonus and RNG beside the uncapped correction" do
    assert length(@fixtures["cases"]) == 32

    for example <- @fixtures["cases"] do
      {before, _} = Program.run(state(example["seed"]), change(example["initial"]))
      assert Power.card_block_bonus(before, "p") == example["before"]
      {after_state, _} = Program.run(before, change(example["addition"]))
      assert Power.card_block_bonus(after_state, "p") == example["initial"] + example["addition"]
      assert example["after"] == min(example["initial"] + example["addition"], 999)
      assert after_state.rng.state == example["rng_state"]
      assert Codec.decode_state(Codec.encode_state(after_state)) == after_state
      assert Powers.fetch!("BGDexterity") == Dexterity.definition()
    end
  end

  test "passive stacks have no artificial 999 ceiling" do
    {ready, _} = Program.run(state(0), change(1000))
    assert ready.powers["p"]["BGDexterity"].stacks == 1000
    assert Power.card_block_bonus(ready, "p") == 1000
    assert Dexterity.definition().max_stacks == nil
  end

  test "removing passive stacks changes later grants without modifying ordinary abilities" do
    {ready, _} = Program.run(state(0), change(3))
    {reduced, _} = Program.run(ready, change(2, :remove_power))
    {granted, _} = Program.run(reduced, Effect.gain_card_block("p", Quantity.literal(:block, 1)))
    assert State.actor!(granted, "p").block == 2
    {removed, _} = Program.run(granted, change(9, :remove_power))
    assert Power.card_block_bonus(removed, "p") == 0
    assert removed.powers == %{}
    {ordinary, _} = Program.run(ready, Effect.gain_block("p", Quantity.literal(:block, 1)))
    assert State.actor!(ordinary, "p").block == 1
  end
end
