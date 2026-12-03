defmodule Spire.HitBonusTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Condition,
    Effect,
    HitBonus,
    Power,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/hit_bonuses.json") |> File.read!() |> :json.decode()
  defp stance(name), do: Enum.find(Spire.Stance.values(), &(Atom.to_string(&1) == name))

  defp power do
    Power.new("anonymous-bonus", [],
      hit_bonuses: [
        HitBonus.new(
          Condition.stance_is(Target.relative(:self), :wrath),
          Quantity.as(:damage, Quantity.power(:stacks))
        )
      ]
    )
  end

  defp apply_power(state, definition, stacks),
    do:
      Program.run(
        state,
        PowerChange.new(:apply_power, "p", definition, Quantity.literal(:count, stacks))
      )
      |> elem(0)

  test "192 Python two-hit plays compare stack-scaled conditional bonuses before Weak and Vulnerable" do
    assert length(@fixtures["cases"]) == 192
    own = Target.relative(:self)

    card =
      Card.new(
        "two-hit",
        Quantity.literal(:energy, 1),
        :attack,
        Program.hits(
          own,
          [Target.relative(:target)],
          [Quantity.literal(:damage, 1)],
          Quantity.literal(:count, 2)
        ),
        target: :enemy
      )

    catalog = Catalog.new([card], %{"two-hit" => card.key})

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
        |> State.put_zones("p", Zones.new(hand: [card.key]))
        |> apply_power(power(), example["stacks"])

      action = Action.play_card(card.key, "e")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {example["after"]["hp"], example["after"]["block"], example["after"]["vulnerable"]}

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").strength == example["strength"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]

      for hit <- Enum.filter(trace, &(&1.op == :hit)) do
        assert hit.power_bonus == if(example["stance"] == "wrath", do: example["stacks"], else: 0)
      end

      assert done.rng.state == example["after"]["rng_state"]

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "the modifier's condition and amount are captured once at group entry" do
    own = Target.relative(:self)

    definition =
      Power.new("block-bonus", [],
        hit_bonuses: [
          HitBonus.new(
            Condition.compare(:gt, Quantity.resource(own, :block), Quantity.literal(:block, 0)),
            Quantity.as(:damage, Quantity.resource(own, :block))
          )
        ]
      )

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, block: 3), "e" => Actor.new(:enemy, 40, 40)})
      |> apply_power(definition, 1)

    body = Program.hits("p", ["p"], [Quantity.literal(:damage, 1)], Quantity.literal(:count, 2))
    {done, trace} = Program.run(initial, body)
    hits = Enum.filter(trace, &(&1.op == :hit))
    assert Enum.map(hits, &{&1.power_bonus, &1.amount, &1.hp_lost}) == [{3, 4, 1}, {3, 4, 4}]
    assert State.actor!(done, "p").block == 0
    assert State.actor!(done, "p").hp == 5
    assert Power.hit_bonus(done, "p") == 0
    assert Program.preview(initial, body) == %{observation: State.observe(done), trace: trace}
  end

  test "owner-only passive bonuses do not affect raw damage, incoming hits or Wrath's end-turn damage" do
    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
      |> State.put_zones("p", Zones.new())

    enemy =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 2)
      ])

    combat = Combat.new(initial, Catalog.new([], %{}), "p", ["e"], %{"e" => enemy}, hand_size: 1)
    {combat, _} = Combat.start(combat)
    state = combat.state |> State.put_stance("p", :wrath) |> apply_power(power(), 8)
    {state, [raw]} = Program.run(state, Effect.damage("e", Quantity.literal(:damage, 1)))
    assert raw.amount == 1
    {done, trace} = Spire.CombatTestHelper.end_turn_and_resolve(%{combat | state: state})
    assert Enum.find(trace, &(&1.op == :damage and &1.target == "p")).amount == 1
    assert Enum.find(trace, &(&1.op == :hit and &1.source == "e")).amount == 2
    assert State.actor!(done.state, "p").hp == 7
  end

  test "typed modifiers compose without names and strict exchange rejects incompatible definitions" do
    definition = power()
    rule = PowerChange.new(:apply_power, "p", definition, Quantity.literal(:count, 2))
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    assert Power.mechanics(%{definition | key: "unseen-name"}) == Power.mechanics(definition)
    assert hd(Power.mechanics(definition).hit_bonuses).amount.unit == :damage

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 8),
        "e" => Actor.new(:enemy, 40, 40)
      })
      |> State.put_stance("p", :wrath)
      |> apply_power(definition, 2)

    other =
      Power.new("other", [],
        hit_bonuses: [HitBonus.new(Condition.all([]), Quantity.literal(:damage, 3))]
      )

    initial = apply_power(initial, other, 1)
    assert Power.hit_bonus(initial, "p") == 5
    {done, trace} = Program.run(initial, Program.hits("p", ["e"], [Quantity.literal(:damage, 1)]))
    hit = Enum.find(trace, &(&1.op == :hit))
    assert {hit.amount, hit.strength_bonus, hit.stance_bonus, hit.power_bonus} == {15, 8, 1, 5}
    assert State.actor!(done, "p").strength == 8
    document = :json.decode(Codec.encode_rule(rule))

    for bad <- [
          Map.put(document, "schema_version", 18),
          update_in(document, ["payload", "power"], &Map.delete(&1, "hit_bonuses")),
          put_in(document, ["payload", "power", "hit_bonuses"], [%{"op" => "execute_code"}])
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    assert_raise ArgumentError, fn ->
      HitBonus.new(Condition.all([]), Quantity.literal(:block, 1))
    end
  end
end
