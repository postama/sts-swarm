defmodule Spire.VirtualAttackTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Scry,
    State,
    Target,
    Trigger,
    TurnStats,
    VirtualAttack,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.TimeWarp
  @fixtures __DIR__ |> Path.join("fixtures/virtual_attack.json") |> File.read!() |> :json.decode()
  defp damage(n), do: Quantity.literal(:damage, n)
  defp count(n), do: Quantity.literal(:count, n)
  defp hit(n), do: Program.hits("p", ["e"], [damage(n)])

  defp state(zones \\ Zones.new()),
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)}, 42)
      |> State.put_zones("p", zones)

  test "192 Python surrogate cases compare shared hit arithmetic and Attack/card count distinction" do
    for example <- @fixtures["cases"] do
      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10, strength: example["strength"], weak: example["weak"]),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: ["held"], discard: ["old"]))

      initial = %{
        initial
        | turn_stats: %{"p" => TurnStats.new(cards_played: 2, attacks_played: 1)}
      }

      [history] = example["history"]

      card =
        Card.new(
          history["key"],
          Quantity.literal(:energy, history["cost"]),
          :attack,
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            damage(example["damage"])
          ]),
          target: :enemy,
          destination: :exhaust,
          tags: [:shiv],
          copyable: history["copyable"],
          copyable_by_history: history["copyable_by_history"]
        )

      rule = VirtualAttack.new("p", hit(example["damage"]), card)
      {done, trace} = Program.run(initial, rule, combat: true)
      expected = example["after"]
      player = State.actor!(done, "p")
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {expected["hp"], expected["block"], expected["vulnerable"]}

      assert {player.weak, player.energy} == {expected["weak"], expected["energy"]}
      assert State.zones!(done, "p").hand == expected["hand"]
      assert State.zones!(done, "p").discard == expected["discard"]
      assert State.zones!(done, "p").playing == []
      stats = TurnStats.get(done, "p")

      assert {stats.cards_played, stats.attacks_played} ==
               {expected["cards"], expected["attacks"]}

      assert done.rng.state == expected["rng_state"]
      assert [%{source: nil, owner: "p", card: ^card}] = done.card_history
      assert done.card_play_snapshots == %{}

      assert Program.preview(initial, rule, combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    end
  end

  test "a non-card Attack activates Attack abilities but not card-play abilities, correcting Python's generic card hook" do
    initial =
      state()
      |> Reactions.register(
        "attack",
        Trigger.new(
          :attack_played,
          Effect.gain_block("p", Quantity.literal(:block, 2))
        )
      )
      |> Reactions.register(
        "card",
        Trigger.new(:card_played, Effect.lose_hp("p", Quantity.literal(:hp, 9)))
      )

    {done, _} = Program.run(initial, VirtualAttack.new("p", hit(1)), combat: true)
    [id] = Reactions.available(done)
    assert Enum.find(done.reactions.pending, &(&1.id == id)).trigger == "attack"
    {done, _} = Reactions.resolve(done, id)
    assert State.actor!(done, "p").block == 2
    assert State.actor!(done, "p").hp == 10
    assert TurnStats.get(done, "p").cards_played == 0
    assert TurnStats.get(done, "p").attacks_played == 1

    card_only =
      state()
      |> Reactions.register(
        "card",
        Trigger.new(
          :card_played,
          Effect.gain_block("p", Quantity.literal(:block, 1))
        )
      )

    {card_only, _} = Program.run(card_only, VirtualAttack.new("p", hit(1)))
    assert card_only.reactions.pending == []

    assert State.actor!(card_only, "p").block ==
             @fixtures["card_trigger_example"]["official_block"]

    assert @fixtures["card_trigger_example"]["python_block"] == 1
  end

  test "each virtual Attack consumes modifiers separately; a multi-hit body remains one Attack" do
    initial = state() |> State.put_actor("p", Actor.new(:player, 10, 10, weak: 1))
    separate = Program.repeat(count(2), VirtualAttack.new("p", hit(4)))
    {twice, _} = Program.run(initial, separate, combat: true)
    assert State.actor!(twice, "e").hp == 93
    assert TurnStats.get(twice, "p").attacks_played == 2
    multi = VirtualAttack.new("p", Program.hits("p", ["e"], [damage(4)], count(2)))
    {grouped, _} = Program.run(initial, multi, combat: true)
    assert State.actor!(grouped, "e").hp == 94
    assert TurnStats.get(grouped, "p").attacks_played == 1
    assert TurnStats.get(grouped, "p").cards_played == 0
  end

  test "virtual attacks bypass card gates and spend neither Energy nor Time Warp allowance" do
    card = Card.new("card", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card], %{"c" => "card"})
    initial = state(Zones.new(hand: ["c"]))

    {initial, _} =
      Program.run(initial, PowerChange.new(:apply_power, "p", TimeWarp.definition(), count(1)))

    {zero, _} = CardPlay.play(initial, catalog, "p", Action.play_card("c"))
    block = Power.new("no-cards", [], restriction: Spire.PowerRestriction.block_card_play())
    {zero, _} = Program.run(zero, PowerChange.new(:apply_power, "p", block, count(1)))
    {done, trace} = Program.run(zero, VirtualAttack.new("p", hit(3)), combat: true)
    assert State.actor!(done, "e").hp == 97
    assert State.actor!(done, "p").energy == 0
    assert done.powers["p"]["BGTimeWarpPower"].stacks == 0
    refute Enum.any?(trace, &(&1.op in [:card_play_budget_spent, :spend_energy, :card_cleanup]))
    assert TurnStats.get(done, "p").cards_played == 1
    assert TurnStats.get(done, "p").attacks_played == 1
  end

  test "virtual finish survives nested choices and precedes the physical parent's continuation" do
    body =
      Program.sequence([
        Scry.new(Target.relative(:self), count(1)),
        Program.hits(Target.relative(:self), [Target.relative(:target)], [damage(2)])
      ])

    parent =
      Card.new(
        "parent",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          VirtualAttack.new(Target.relative(:self), body),
          Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1))
        ]),
        target: :enemy
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([parent, idle], %{"p" => "parent", "top" => "idle"})

    {waiting, _} =
      CardPlay.play(
        state(Zones.new(hand: ["p"], draw: ["top"])),
        catalog,
        "p",
        Action.play_card("p", "e")
      )

    assert TurnStats.get(waiting, "p").attacks_played == 0

    {done, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), [], combat: true)

    assert Choices.preview(waiting, [], combat: true) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert TurnStats.get(done, "p").attacks_played == 1
    assert TurnStats.get(done, "p").cards_played == 1
    assert State.zones!(done, "p").discard == ["p"]

    assert Enum.find_index(trace, &(&1.op == :virtual_attack_finished)) <
             Enum.find_index(trace, &(&1.op == :gain_block))
  end

  test "lethal finish records the Attack while interrupting remaining printed effects" do
    initial = state() |> State.put_actor("e", Actor.new(:enemy, 1, 100))

    rule =
      Program.sequence([
        VirtualAttack.new("p", hit(2)),
        Effect.gain_block("p", Quantity.literal(:block, 3))
      ])

    {won, trace} = Program.run(initial, rule, combat: true)
    assert State.outcome(won) == :won
    assert State.actor!(won, "p").block == 0
    assert TurnStats.get(won, "p").attacks_played == 1
    assert TurnStats.get(won, "p").cards_played == 0
    assert Enum.any?(trace, &(&1.op == :virtual_attack_finished))
  end

  test "a retained physical source does not give its memory to a non-card Attack" do
    amount =
      Quantity.add(
        damage(1),
        Quantity.as(
          :damage,
          Quantity.scale(Quantity.played_card(:retained_last_turn), 2)
        )
      )

    parent =
      Card.new(
        "parent",
        Quantity.literal(:energy, 0),
        :skill,
        VirtualAttack.new(
          Target.relative(:self),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [amount])
        ),
        target: :enemy
      )

    catalog = Catalog.new([parent], %{"parent" => "parent"})
    initial = state(Zones.new(hand: ["parent"], retained: ["parent"]))
    {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("parent", "e"))
    assert State.actor!(done, "e").hp == 99
    assert TurnStats.get(done, "p").cards_played == 1
    assert TurnStats.get(done, "p").attacks_played == 1
    assert State.zones!(done, "p").retained == []
  end

  test "worker rules preserve typed lifecycle counts and reject card-count or budget substitutions" do
    rule = VirtualAttack.new("p", hit(1))
    metadata = Program.mechanics(rule)
    assert metadata.attack_plays == %{op: :literal, unit: :count, value: 1}
    assert metadata.card_plays == %{op: :literal, unit: :count, value: 0}
    document = Codec.encode_rule(rule) |> :json.decode()

    for {path, value} <- [
          {["payload", "card_plays", "value"], 1},
          {["payload", "spends_card_budget"], true}
        ] do
      bad = put_in(document, path, value)

      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    finish = VirtualAttack.finish("p")
    assert Codec.decode_rule(Codec.encode_rule(finish)) == finish
  end

  test "virtual history is visible before a nested choice without creating a physical card" do
    definition =
      Card.new("virtual", Quantity.literal(:energy, 0), :attack, hit(2),
        copyable: false,
        copyable_by_history: true
      )

    rule = VirtualAttack.new("p", Spire.ChooseEnemy.new("p", :enemy, hit(2)), definition)
    initial = state()
    {waiting, _} = Program.run(initial, rule)
    assert [%{source: nil, card: ^definition}] = waiting.card_history
    assert waiting.card_instances == %{}
    assert TurnStats.get(waiting, "p").cards_played == 0
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e")
    assert length(done.card_history) == 1
    assert TurnStats.get(done, "p").attacks_played == 1
    assert Spire.CardHistory.last_match(done, "p", 0).card == definition
    assert Card.mechanics(%{definition | key: "renamed"}) == Card.mechanics(definition)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    assert_raise ArgumentError, fn ->
      VirtualAttack.new("p", hit(1), %{definition | kind: :skill})
    end
  end
end
