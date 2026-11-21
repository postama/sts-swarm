defmodule Spire.RetainGrantsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardAbilities,
    CardMove,
    CardRef,
    CardRetention,
    Catalog,
    ChooseCards,
    Choices,
    Codec,
    Combat,
    Condition,
    Die,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/retain_grants.json") |> File.read!() |> :json.decode()

  defp card(key, options \\ []),
    do: Card.new(key, Quantity.literal(:energy, 0), :skill, Program.sequence([]), options)

  defp state(zones),
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)}, 42)
      |> State.put_zones("p", zones)

  defp combat(cards, copies, zones) do
    catalog = Catalog.new(cards, copies)
    state = state(zones) |> CardAbilities.sync(catalog, "p")
    state = %{state | die: %Die{initial: 3, face: 3, locked: true}}

    state =
      Reactions.register(
        state,
        "enemy-boundary",
        Trigger.new(:enemy_turn_start, Program.sequence([]))
      )

    Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, phase: :play, turn: 1)
  end

  defp cleanup(combat) do
    cond do
      combat.phase != :discard ->
        combat

      Reactions.available(combat.state) != [] ->
        [id | _] = Reactions.available(combat.state)
        {next, _} = Combat.step(combat, {:reaction, id})
        cleanup(next)

      true ->
        case Combat.legal_actions(combat) do
          [{:discard, _} = action | _] ->
            {next, _} = Combat.step(combat, action)
            cleanup(next)

          _ ->
            combat
        end
    end
  end

  defp snapshot(combat, expected) do
    zones = State.zones!(combat.state, "p")
    assert zones.hand == expected["hand"]
    assert zones.discard == expected["discard"]
    assert zones.exhaust == expected["exhaust"]
    assert zones.retained == expected["retained"]
    assert zones.retain_grants == expected["retain_grants"]
    assert State.actor!(combat.state, "p").hp == expected["hp"]
    assert Combat.observe(combat).state.zones["p"].retain_grants == zones.retain_grants
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end

  test "32 Python checkpoints distinguish copies, prior memory, inherent Retain and Ethereal across two cleanups" do
    for example <- @fixtures["cases"] do
      shared =
        card("shared",
          ethereal: example["ethereal"],
          retain: example["inherent"],
          intrinsic: [
            Trigger.new(
              :card_turn_end,
              Effect.lose_hp(Target.relative(:self), Quantity.literal(:hp, 1))
            )
          ]
        )

      combat =
        combat(
          [shared, card("normal"), card("permanent", retain: true)],
          %{"a" => "shared", "b" => "shared", "normal" => "normal", "permanent" => "permanent"},
          Zones.new(hand: example["initial"]["hand"], retained: example["initial"]["retained"])
        )

      {state, _} =
        Program.run(
          combat.state,
          Program.sequence(
            Enum.map(example["initial"]["retain_grants"], &CardRetention.new("p", &1))
          )
        )

      combat = %{combat | state: state}
      snapshot(combat, example["initial"])
      {ending, _} = Combat.step(combat, :end_turn)
      # Printed end-turn text can resolve before Ethereal, as in the reference checkpoint.
      ending =
        Enum.reduce(["a", "b"], ending, fn copy, acc ->
          pending =
            Enum.find(acc.state.reactions.pending, fn reaction ->
              match?(%Effect{op: :lose_hp}, reaction.body) and
                reaction.trigger ==
                  "@intrinsic/cA/" <> Base.url_encode64(copy, padding: false) <> "/0"
            end)

          {next, _} = Combat.step(acc, {:reaction, pending.id})
          next
        end)

      first = cleanup(ending)
      snapshot(first, example["first"])
      # A second explicit post-setup cleanup checkpoint, without an enemy phase or draw.
      state = %{first.state | reactions: %{first.state.reactions | pending: []}}
      second = %{first | phase: :play, state: state}
      {second, _} = Combat.step(second, :end_turn)
      second = cleanup(second)
      snapshot(second, example["second"])
    end
  end

  test "chosen discard recovery grants Retain after movement, keeps other copies ordinary and preserves mechanics" do
    own = Target.relative(:self)
    copy = CardRef.relative(:chosen)

    rule =
      ChooseCards.new(
        own,
        :discard,
        Quantity.literal(:count, 1),
        Quantity.literal(:count, 1),
        Program.sequence([CardMove.new(own, copy, :discard, :hand), CardRetention.new(own, copy)])
      )

    rule = Program.bind_targets(rule, %{self: "p"})
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    catalog = Catalog.new([card("shared")], %{"a" => "shared", "b" => "shared"})
    initial = state(Zones.new(hand: ["a"], discard: ["b"]))
    {waiting, _} = Program.run(initial, rule, catalog: catalog)
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["b"])
    assert State.zones!(done, "p").hand == ["a", "b"]
    assert State.zones!(done, "p").retain_grants == ["b"]
    assert State.zones!(done, "p").retained == []
    {again, trace} = Program.run(done, CardRetention.new("p", "b"))
    assert again == done
    assert hd(trace).before
    mechanics = Program.mechanics(rule).body.effects |> List.last()
    assert mechanics.op == :retain_card
    assert mechanics.expires == :end_turn_discard
    assert mechanics.card == %{binding: :chosen}
  end

  test "leaving and redrawing a copy clears the grant and previous retention independently" do
    initial = state(Zones.new(hand: ["a"], retained: ["a"], retain_grants: ["a"]))

    {done, _} =
      Program.run(
        initial,
        Program.sequence([
          CardMove.new("p", "a", :hand, :draw),
          Effect.draw("p", Quantity.literal(:count, 1))
        ])
      )

    assert State.zones!(done, "p").hand == ["a"]
    assert State.zones!(done, "p").retain_grants == []
    assert State.zones!(done, "p").retained == []
    refute Condition.evaluate(Condition.card_retention_granted("p", "a"), done)

    assert_raise ArgumentError, fn ->
      CardRetention.resolve(state(Zones.new(discard: ["a"])), CardRetention.new("p", "a"))
    end

    for grants <- [["missing"], ["a", "a"]] do
      assert_raise ArgumentError, fn -> Zones.new(hand: ["a"], retain_grants: grants) end
    end
  end

  test "a grant resolved after Ethereal queues suppresses that exhaust, preserving printed end-turn text" do
    c =
      card("shared",
        ethereal: true,
        intrinsic: [
          Trigger.new(
            :card_turn_end,
            Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2))
          )
        ]
      )

    combat = combat([c], %{"a" => "shared"}, Zones.new(hand: ["a"]))

    state =
      Reactions.register(
        combat.state,
        "grant",
        Trigger.new(:turn_end, CardRetention.new("p", "a"))
      )

    {ending, _} = Combat.step(%{combat | state: state}, :end_turn)
    grant = Enum.find(ending.state.reactions.pending, &(&1.trigger == "grant"))
    {granted, _} = Combat.step(ending, {:reaction, grant.id})
    assert Codec.decode_combat(Codec.encode_combat(granted)) == granted
    ethereal = Enum.find(granted.state.reactions.pending, &match?(%CardMove{}, &1.body))
    preview = Combat.preview(granted, {:reaction, ethereal.id})
    {saved, trace} = Combat.step(granted, {:reaction, ethereal.id})
    assert preview == %{observation: Combat.observe(saved), trace: trace}
    assert Enum.any?(trace, &match?(%{op: :reaction_skipped}, &1))
    done = cleanup(saved)
    assert State.actor!(done.state, "p").block == 2
    assert State.zones!(done.state, "p").hand == ["a"]
    assert State.zones!(done.state, "p").retained == ["a"]
    assert State.zones!(done.state, "p").retain_grants == []
  end

  test "grant predicates bind actor and copy references and serialize with exact duration" do
    condition =
      Condition.card_retention_granted(Target.relative(:self), CardRef.relative(:source))

    trigger =
      Trigger.new(
        :card_turn_end,
        CardRetention.new(Target.relative(:self), CardRef.relative(:source)),
        condition: Condition.negate(condition)
      )

    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger
    bound = Trigger.bind_targets(trigger, %{self: "p", source_card: "a"})
    assert Condition.evaluate(bound.condition, state(Zones.new(hand: ["a"])))
    rule = CardRetention.new("p", "a")
    document = Codec.encode_rule(rule) |> :json.decode()

    for expires <- ["next_turn_reset", "permanent"] do
      bad = put_in(document, ["payload", "expires"], expires)

      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    assert Codec.encode_rule(rule) == Codec.encode_rule(CardRetention.new("p", "a"))
  end
end
