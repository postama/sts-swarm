defmodule Spire.ShivBonusTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Condition,
    Effect,
    HitBonus,
    Power,
    PowerChange,
    Program,
    Quantity,
    Shivs,
    State,
    Target,
    TurnStats,
    VirtualAttack,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/shiv_bonuses.json") |> File.read!() |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)
  defp damage(n), do: Quantity.literal(:damage, n)

  defp scoped(key \\ "scoped", options \\ []) do
    Power.new(
      key,
      [],
      Keyword.merge(
        [
          hit_bonuses: [
            HitBonus.new(
              Condition.all([]),
              Quantity.as(:damage, Quantity.power(:stacks)),
              applies_to: :shiv_token
            )
          ]
        ],
        options
      )
    )
  end

  defp change(power, n, owner \\ "p", op \\ :apply_power),
    do: PowerChange.new(op, owner, power, count(n))

  defp state,
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new())

  test "144 actual Python Accuracy sequences compare 432 token and ordinary Attack outcomes" do
    assert length(@fixtures["cases"]) == 144

    card =
      Card.new(
        "ordinary",
        Quantity.literal(:energy, 0),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [damage(1)]),
        target: :enemy
      )

    catalog = Catalog.new([card], %{"ordinary" => "ordinary"})

    for example <- @fixtures["cases"] do
      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, strength: 2, weak: example["weak"]),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: ["ordinary"]))
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> Shivs.put("p", 2)

      {initial, _} = Program.run(initial, change(scoped(), example["stacks"]))

      Enum.zip([:shiv, :ordinary, :shiv], example["steps"])
      |> Enum.reduce(initial, fn {action, expected}, current ->
        {done, preview, trace} =
          if action == :shiv do
            rule = Shivs.use("p", "e")
            {done, trace} = Program.run(current, rule, combat: true)
            {done, Program.preview(current, rule, combat: true), trace}
          else
            action = Action.play_card("ordinary", "e")
            {done, trace} = CardPlay.play(current, catalog, "p", action)
            {done, CardPlay.preview(current, catalog, "p", action), trace}
          end

        enemy = State.actor!(done, "e")
        player = State.actor!(done, "p")

        assert {enemy.hp, enemy.block, enemy.vulnerable, player.weak, player.energy} ==
                 {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
                  expected["energy"]}

        assert Power.hit_bonus(done, "p", :shiv_token) == expected["bonus"]
        assert Shivs.count(done, "p") == expected["shivs"]

        assert {TurnStats.get(done, "p").cards_played, TurnStats.get(done, "p").attacks_played} ==
                 {expected["cards"], expected["attacks"]}

        assert State.zones!(done, "p").hand == expected["hand"]
        assert State.zones!(done, "p").discard == expected["discard"]
        assert done.rng.state == expected["rng_state"]
        assert preview == %{observation: State.observe(done), trace: trace}
        assert Codec.decode_state(Codec.encode_state(done)) == done
        done
      end)
    end
  end

  test "scoped passive bonuses stack, cap and disappear live without mutable duplicate bonus state" do
    power = scoped("renamable", max_stacks: 3)
    {one, _} = Program.run(state(), change(power, 1))
    {three, _} = Program.run(one, change(power, 7))
    assert Power.hit_bonus(three, "p", :shiv_token) == 3
    assert Power.hit_bonus(three, "p") == 0
    assert Power.hit_bonus(three, "q", :shiv_token) == 0
    {two, _} = Program.run(three, change(power, 1, "p", :remove_power))
    assert Power.hit_bonus(two, "p", :shiv_token) == 2
    {removed, _} = Program.run(two, change(power, 2, "p", :remove_power))
    assert Power.hit_bonus(removed, "p", :shiv_token) == 0
    assert removed.powers == %{}
    assert three.reactions.triggers == %{}
    assert Power.mechanics(%{power | key: "another-name"}) == Power.mechanics(power)
  end

  test "all-hit bonuses and token-only bonuses compose once before Weak and Vulnerable" do
    all = Power.new("all", [], hit_bonuses: [HitBonus.new(Condition.all([]), damage(4))])

    conditional =
      Power.new("conditional", [],
        hit_bonuses: [
          HitBonus.new(
            Condition.stance_is(Target.relative(:self), :wrath),
            Quantity.as(:damage, Quantity.power(:stacks)),
            applies_to: :shiv_token
          )
        ]
      )

    initial =
      state()
      |> State.put_stance("p", :wrath)
      |> Shivs.put("p", 1)
      |> State.put_actor("p", Actor.new(:player, 10, 10, strength: 2, weak: 1))
      |> State.put_actor("e", Actor.new(:enemy, 100, 100, vulnerable: 1))

    {initial, _} =
      Program.run(initial, Program.sequence([change(all, 1), change(conditional, 3)]))

    assert Power.hit_bonus(initial, "p") == 4
    assert Power.hit_bonus(initial, "p", :shiv_token) == 7
    {done, trace} = Program.run(initial, Shivs.use("p", "e"))
    # 1 base + 2 Strength + 1 Wrath + 4 global + 3 scoped; Weak/Vulnerable cancel.
    assert State.actor!(done, "e").hp == 89
    hit = Enum.find(trace, &(&1.op == :hit))
    assert hit.base_amount == 1
    assert hit.power_bonus == 7

    {ordinary, _} =
      Program.run(initial, VirtualAttack.new("p", Program.hits("p", ["e"], [damage(1)])))

    assert State.actor!(ordinary, "e").hp == 92
    {raw, _} = Program.run(initial, Effect.damage("e", damage(1)))
    assert State.actor!(raw, "e").hp == 99
    calm = State.put_stance(initial, "p", :calm)
    assert Power.hit_bonus(calm, "p", :shiv_token) == 4
  end

  test "overflow token Attacks gain the same bonus without consuming stored tokens" do
    {initial, _} = Program.run(Shivs.put(state(), "p", 5), change(scoped(), 3))
    {waiting, _} = Program.run(initial, Shivs.gain("p", count(2)), combat: true)

    {waiting, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["e"], combat: true)

    assert State.actor!(waiting, "e").hp == 96
    preview = Choices.preview(waiting, ["e"], combat: true)
    {done, trace} = Choices.resolve(waiting, ["e"], combat: true)
    assert preview == %{observation: State.observe(done), trace: trace}
    assert State.actor!(done, "e").hp == 92
    assert Shivs.count(done, "p") == 5
    assert TurnStats.get(done, "p").attacks_played == 2
    assert TurnStats.get(done, "p").cards_played == 0
  end

  test "a physical card's Shiv tag does not change its hit kind or gain the token-only bonus" do
    card =
      Card.new(
        "surrogate",
        Quantity.literal(:energy, 0),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [damage(1)]),
        target: :enemy,
        tags: [:shiv]
      )

    catalog = Catalog.new([card], %{"copy" => "surrogate"})
    initial = State.put_zones(state(), "p", Zones.new(hand: ["copy"]))
    {initial, _} = Program.run(initial, change(scoped(), 3))
    {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))
    assert State.actor!(done, "e").hp == 99
    assert TurnStats.get(done, "p").cards_played == 1
  end

  test "kind survives all binding paths and unknown or missing kinds and scopes are rejected" do
    rule =
      Program.hits(
        Target.relative(:self),
        [Target.relative(:target)],
        [Quantity.as(:damage, Quantity.power(:stacks))],
        Quantity.event_amount(:count),
        kind: :shiv_token
      )
      |> Program.bind_targets(%{self: "p", target: "e"})
      |> Program.bind(count(1))
      |> Program.bind_context(%{power_stacks: 2})

    assert Program.mechanics(rule).kind == :shiv_token
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    document = Codec.encode_rule(rule) |> :json.decode()

    for payload <- [
          Map.delete(document["payload"], "kind"),
          Map.put(document["payload"], "kind", "any_code")
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(%{document | "payload" => payload})))
      end
    end

    definition = Codec.encode_rule(change(scoped(), 1)) |> :json.decode()
    bonus = hd(definition["payload"]["power"]["hit_bonuses"])

    for invalid <- [Map.delete(bonus, "applies_to"), Map.put(bonus, "applies_to", "card_name")] do
      bad = put_in(definition, ["payload", "power", "hit_bonuses"], [invalid])

      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    assert_raise ArgumentError, fn ->
      HitBonus.new(Condition.all([]), damage(1), applies_to: :card_name)
    end

    assert_raise ArgumentError, fn ->
      Program.hits("p", ["e"], [damage(1)], count(1), kind: :card_name)
    end
  end
end
