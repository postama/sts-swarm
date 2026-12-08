defmodule Spire.OptionalEnemyChoiceTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    ChooseEnemy,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  def probe do
    own = Target.relative(:self)
    target = Target.relative(:target)
    hit = Program.hits(own, [target], [Quantity.literal(:damage, 3)])

    both =
      Program.hits(own, [target, Target.relative(:chosen_enemy)], [Quantity.literal(:damage, 3)])

    Card.new(
      "probe",
      Quantity.literal(:energy, 2),
      :attack,
      ChooseEnemy.new(own, :enemy, both, exclude: [target], optional: true, if_none: hit),
      target: :enemy
    )
  end

  test "36 actual source scenarios compare every legal optional different-enemy pair" do
    assert Spire.OptionalOtherFixture.verify([probe()], "optional_other") == 36
  end

  test "empty optional choice executes its fallback and public optional selections survive exchange" do
    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "a" => Actor.new(:enemy, 10, 10),
        "b" => Actor.new(:enemy, 0, 10)
      })
      |> State.put_zones("p", Zones.new())

    choice =
      ChooseEnemy.new(
        "p",
        :enemy,
        Effect.damage(Target.relative(:chosen_enemy), Quantity.literal(:damage, 2)),
        exclude: ["a"],
        optional: true,
        if_none: Effect.gain_energy("p", Quantity.literal(:energy, 1))
      )

    {done, _} = Program.run(initial, choice)
    assert done.pending_choice == nil
    assert State.actor!(done, "p").energy == 1

    for selected <- [[], ["a"]],
        do:
          assert(
            Codec.decode_combat_action(Codec.encode_combat_action({:choose_enemy, selected})) ==
              {:choose_enemy, selected}
          )

    assert Codec.decode_rule(Codec.encode_rule(choice)) == choice
  end

  test "required choices keep their binary interface; invalid optional or excluded selections fail" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "a" => Actor.new(:enemy, 10, 10),
        "b" => Actor.new(:enemy, 10, 10)
      })

    choice = ChooseEnemy.new("p", :enemy, Program.sequence([]), optional: true, exclude: ["a"])
    {waiting, _} = Program.run(state, choice)
    assert Choices.available(waiting) == [[], ["b"]]
    malformed = %{waiting | pending_choice: %{waiting.pending_choice | maximum: 2}}
    assert_raise ArgumentError, fn -> Choices.validate_state!(malformed) end

    for selected <- ["b", ["a"], ["a", "b"]],
        do: assert_raise(ArgumentError, fn -> Choices.resolve(waiting, selected) end)

    {required, _} = Program.run(state, ChooseEnemy.new("p", :enemy, Program.sequence([])))
    assert Choices.available(required) == ["a", "b"]

    assert_raise ArgumentError, fn ->
      ChooseEnemy.new("p", :enemy_row, Program.sequence([]), exclude: ["a"])
    end

    assert_raise ArgumentError, fn ->
      Program.run(state, ChooseEnemy.new("p", :enemy, Program.sequence([]), exclude: ["p"]))
    end
  end
end
