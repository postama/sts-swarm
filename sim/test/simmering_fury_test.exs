defmodule Spire.SimmeringFuryTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Effect, Power, PowerChange, Program, Quantity, State}
  alias Spire.Content.BoardGame.Powers.SimmeringFury
  @fixtures __DIR__ |> Path.join("fixtures/hit_bonuses.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Spire.Stance.values(), &(Atom.to_string(&1) == name))

  defp change(count, op \\ :apply_power),
    do: PowerChange.new(op, "p", SimmeringFury.definition(), Quantity.literal(:count, count))

  test "the registered Power matches all 192 reference hit-bonus resource outcomes" do
    assert length(@fixtures["cases"]) == 192

    for example <- @fixtures["cases"] do
      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: 3,
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_stance("p", stance(example["stance"]))

      {initial, _} = Program.run(initial, change(example["stacks"]))

      body =
        Program.sequence([
          Effect.spend_energy("p", Quantity.literal(:energy, 1)),
          Program.hits("p", ["e"], [Quantity.literal(:damage, 1)], Quantity.literal(:count, 2))
        ])

      {done, trace} = Program.run(initial, body)
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {example["after"]["hp"], example["after"]["block"], example["after"]["vulnerable"]}

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").strength == example["strength"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert done.rng.state == example["after"]["rng_state"]
      assert Program.preview(initial, body) == %{observation: State.observe(done), trace: trace}
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    assert Power.mechanics(%{SimmeringFury.definition() | key: "renamed"}) ==
             Power.mechanics(SimmeringFury.definition())

    assert Codec.decode_rule(Codec.encode_rule(change(2))) == change(2)
  end

  test "stacking and removal change future Wrath bonuses without modifying Strength or installing triggers" do
    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 8),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_stance("p", :wrath)

    {two, _} = Program.run(initial, change(2))
    assert Power.hit_bonus(two, "p") == 2
    assert two.reactions.triggers == %{}
    {three, _} = Program.run(two, change(1))
    assert Power.hit_bonus(three, "p") == 3
    {one, _} = Program.run(three, change(2, :remove_power))
    assert Power.hit_bonus(one, "p") == 1
    assert State.actor!(one, "p").strength == 8
    calm = State.put_stance(one, "p", :calm)
    assert Power.hit_bonus(calm, "p") == 0
    {removed, _} = Program.run(calm, change(1, :remove_power))
    assert removed.powers == %{}
  end
end
