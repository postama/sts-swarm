defmodule Spire.QuantityProductTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardFilter,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Target,
    Trigger,
    Zones
  }

  test "a captured event count times a live resource produces one damage event, not repeated hits" do
    target = Target.event(:actor)

    amount =
      Quantity.multiply(
        Quantity.as(:damage, Quantity.resource("p", :strength)),
        Quantity.event_amount(:count)
      )

    trigger = Trigger.new(:debuff_applied, Effect.damage(target, amount), actor_role: :enemy)

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 2),
        "e" => Actor.new(:enemy, 30, 30, block: 3)
      })
      |> Reactions.register("per-token", trigger)
      |> Reactions.register(
        "hp-loss",
        Trigger.new(:damage_hp_lost, Effect.gain_energy("p", Quantity.literal(:energy, 1)),
          actor: "e"
        )
      )

    {queued, _} = Resolver.resolve(state, Effect.apply_weak("e", Quantity.literal(:weak, 3)))
    state = State.put_actor(queued, "p", %{State.actor!(queued, "p") | strength: 4})
    [id] = Reactions.available(state)
    {done, trace} = Reactions.resolve(Codec.decode_state(Codec.encode_state(state)), id)
    damage = Enum.filter(trace, &(&1.op == :damage))
    assert length(damage) == 1
    assert hd(damage).amount == 12
    assert hd(damage).hp_lost == 9
    assert length(Reactions.available(done)) == 1
    assert State.actor!(done, "e").hp == 21
    assert Reactions.preview(state, id) == %{observation: State.observe(done), trace: trace}
  end

  test "products preserve units and traverse card-count, target, saved-value and play contexts" do
    card = Card.new("skill", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card], %{"a" => "skill", "b" => "skill"})

    state =
      State.new(%{"p" => Actor.new(:player, 4, 10)})
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    product =
      Quantity.multiply(
        Quantity.literal(:hp, 2),
        Quantity.card_count(Target.relative(:self), :hand, CardFilter.kind(:skill))
      )

    bound = Quantity.bind_targets(product, %{self: "p"})
    assert Quantity.evaluate(bound, state, catalog) == 4
    rule = Effect.heal("p", bound)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    {healed, _} = Program.run(state, rule, catalog: catalog)
    assert State.actor!(healed, "p").hp == 8

    scoped =
      Quantity.multiply(
        Quantity.as(:damage, Quantity.played_card(:x_energy)),
        Quantity.saved(:count)
      )
      |> Quantity.bind_play(%{x_energy: 3, saved_quantity: Quantity.literal(:count, 4)})

    assert Quantity.evaluate(scoped, state) == 12
    assert Quantity.mechanics(product).unit == :hp
    assert Quantity.mechanics(product).count.unit == :count

    assert Quantity.evaluate(
             Quantity.multiply(Quantity.literal(:damage, 9), Quantity.literal(:count, 0)),
             state
           ) == 0
  end

  test "only count factors are valid and strict exchange rejects altered output units" do
    assert_raise FunctionClauseError, fn ->
      Quantity.multiply(Quantity.literal(:damage, 2), Quantity.literal(:energy, 3))
    end

    rule =
      Effect.damage(
        "p",
        Quantity.multiply(Quantity.literal(:damage, 2), Quantity.literal(:count, 3))
      )

    encoded = :json.decode(Codec.encode_rule(rule))
    wrong = put_in(encoded, ["payload", "amount", "unit"], "hp")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(wrong) |> IO.iodata_to_binary())
    end

    wrong = put_in(encoded, ["payload", "amount", "count", "unit"], "energy")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(wrong) |> IO.iodata_to_binary())
    end
  end
end
