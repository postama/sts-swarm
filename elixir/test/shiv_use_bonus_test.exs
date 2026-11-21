defmodule Spire.ShivUseBonusTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    ChooseEnemy,
    Choices,
    Codec,
    PowerChange,
    Program,
    Quantity,
    Shivs,
    State,
    Target,
    TurnStats
  }

  alias Spire.Content.BoardGame.Powers.Accuracy
  @fixtures __DIR__ |> Path.join("fixtures/shiv_use_bonus.json") |> File.read!() |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)
  defp damage(n), do: Quantity.literal(:damage, n)

  defp initial,
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> Shivs.put("p", 2)

  test "96 actual Python bonus uses compare shared arithmetic with Accuracy, Weak, Vulnerable and Wrath" do
    assert length(@fixtures["cases"]) == 96

    for example <- @fixtures["cases"] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, strength: 2, weak: example["weak"]),
          "e" =>
            Actor.new(:enemy, 100, 100,
              block: example["block"],
              vulnerable: example["vulnerable"]
            )
        })
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> Shivs.put("p", 1)

      {state, _} =
        Program.run(
          state,
          PowerChange.new(:apply_power, "p", Accuracy.definition(), count(example["accuracy"]))
        )

      rule = Shivs.use("p", "e", damage(example["bonus"]))
      {done, trace} = Program.run(state, Codec.decode_rule(Codec.encode_rule(rule)), combat: true)
      expected = example["after"]
      enemy = State.actor!(done, "e")
      player = State.actor!(done, "p")

      assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy} ==
               {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
                expected["energy"]}

      assert Shivs.count(done, "p") == expected["shivs"]
      assert TurnStats.get(done, "p").cards_played == expected["cards"]
      assert TurnStats.get(done, "p").attacks_played == expected["attacks"]
      assert done.rng.state == expected["rng_state"]

      assert Program.preview(state, rule, combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "a per-use bonus neither changes future default uses nor persists in pool state" do
    {state, _} = Program.run(initial(), Shivs.use("p", "e", damage(2)))
    assert State.actor!(state, "e").hp == 97
    {done, _} = Program.run(state, Shivs.use("p", "e"))
    assert State.actor!(done, "e").hp == 96
    assert Shivs.count(done, "p") == 0
    assert done.powers == %{}
  end

  test "target, event and Power context binding preserve a typed temporary bonus" do
    rule =
      Shivs.use(Target.relative(:self), Target.relative(:target), Quantity.event_amount(:damage))
      |> Program.bind_targets(%{self: "p", target: "e"})
      |> Program.bind(damage(2))

    {done, _} = Program.run(initial(), rule)
    assert State.actor!(done, "e").hp == 97

    context =
      Shivs.use("p", "e", Quantity.as(:damage, Quantity.power(:stacks)))
      |> Program.bind_context(%{power_stacks: 3})

    {done, _} = Program.run(initial(), context)
    assert State.actor!(done, "e").hp == 96
    assert Codec.decode_rule(Codec.encode_rule(context)) == context
    assert Program.mechanics(context).bonus_damage.unit == :damage
    assert_raise ArgumentError, fn -> Shivs.use("p", "e", count(1)) end
    document = Codec.encode_rule(context) |> :json.decode()
    bad = put_in(document, ["payload", "bonus_damage", "unit"], "count")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    bad = put_in(document, ["payload", "attack", "body", "amounts"], [])

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end
  end

  test "snapshotted pool count composes with separate target choices and bonus-bearing uses" do
    body =
      Program.snapshot(
        Quantity.resource("p", :shivs),
        Program.repeat(
          Quantity.saved(:count),
          ChooseEnemy.new("p", :enemy, Shivs.use("p", Target.relative(:chosen_enemy), damage(1)))
        )
      )

    {waiting, _} = Program.run(initial(), body)
    {waiting, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e")
    assert Shivs.count(waiting, "p") == 1
    assert State.actor!(waiting, "e").hp == 98
    assert Choices.available(waiting) == ["e"]
    {done, trace} = Choices.resolve(waiting, "e")
    assert Choices.preview(waiting, "e") == %{observation: State.observe(done), trace: trace}
    assert State.actor!(done, "e").hp == 96
    assert Shivs.count(done, "p") == 0
    assert TurnStats.get(done, "p").attacks_played == 2
    assert TurnStats.get(done, "p").cards_played == 0
  end
end
