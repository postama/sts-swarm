defmodule Spire.PotionTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, Combat, Effect, Potion, PotionInventory, Program, Quantity}
  alias Spire.{Resolver, State, Target, Zones}

  defp combat(items, options \\ []) do
    state =
      %{"p" => Actor.new(:player, 3, 8), "e" => Actor.new(:enemy, 8, 8)}
      |> State.new()
      |> State.put_zones("p", Zones.new())
      |> PotionInventory.put("p", PotionInventory.new(items, Keyword.get(options, :limit, 3)))

    state = %{state | die: %Spire.Die{initial: 1, face: 1, locked: true}}

    Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])},
      phase: :play,
      turn: 1
    )
  end

  test "capacity and copies survive serialization and one use consumes one slot" do
    potion = Potion.new("energy", body: Effect.gain_energy(Target.relative(:self), q(:energy, 2)))
    combat = combat([potion, potion], limit: 2)
    action = {:use_potion, 0}

    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    assert {:full, _} = PotionInventory.gain(combat.state, "p", potion)
    assert_raise ArgumentError, fn -> PotionInventory.new([potion, potion, potion], 2) end

    preview = Combat.preview(combat, action)
    {used, trace} = Combat.step(combat, action)
    assert preview.observation == Combat.observe(used)
    assert preview.trace == trace
    assert State.actor!(used.state, "p").energy == 2
    assert PotionInventory.get(used.state, "p").items == [potion]
    assert {:ok, _} = PotionInventory.gain(used.state, "p", potion)
    assert {:use_potion, 1} in Combat.legal_actions(combat)
    refute {:use_potion, 1} in Combat.legal_actions(used)
  end

  test "draw preview consumes the visible item and stops before revealing unknown cards" do
    potion = Potion.new("draw", body: Effect.draw(Target.relative(:self), q(:count, 1)))
    base = combat([potion])
    state = State.put_zones(base.state, "p", Zones.new(draw: ["hidden"]))
    preview = Combat.preview(%{base | state: state}, {:use_potion, 0})

    assert preview.status == :requires_chance
    assert preview.observation.state.potions["p"].items == []
    assert preview.observation.state.zones["p"].hand == []
  end

  test "lethal response uses each physical copy once for damage or direct HP loss" do
    potion = Potion.new("revive", lethal_revival: q(:hp, 2))
    combat = combat([potion, potion])
    refute {:use_potion, 0} in Combat.legal_actions(combat)

    {state, damage} = Resolver.resolve(combat.state, Effect.damage("p", q(:damage, 5)))
    assert damage.lethal_revival.restored_hp == 2
    assert State.actor!(state, "p").hp == 2
    assert PotionInventory.get(state, "p").items == [potion]

    {state, loss} = Resolver.resolve(state, Effect.lose_hp("p", q(:hp, 3)))
    assert loss.lethal_revival.restored_hp == 2
    assert PotionInventory.get(state, "p").items == []

    {state, _} = Resolver.resolve(state, Effect.lose_hp("p", q(:hp, 3)))
    assert State.outcome(state) == :lost
  end

  test "physical offers preserve hidden order and recycle used, skipped, and discarded copies" do
    owner = Target.relative(:self)
    offer = Potion.new("offer", body: Spire.PotionReward.new(owner, q(:count, 2)))
    first = Potion.new("first", body: Effect.gain_energy(owner, q(:energy, 1)))
    second = Potion.new("second", body: Effect.gain_block(owner, q(:block, 2)))
    base = combat([first, offer], limit: 2)
    state = PotionInventory.put_deck(base.state, [first, second])
    base = %{base | state: state}
    action = {:use_potion, 1}

    preview = Combat.preview(base, action)
    assert preview.status == :requires_chance
    assert preview.observation.state.potion_offers == %{}
    assert preview.observation.state.potion_deck_count == 3

    {combat, _} = Combat.step(base, action)
    assert PotionInventory.offers(combat.state, "p") == [first, second]
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    {combat, _} = Combat.step(combat, {:claim_potion_offer, 1})
    actions = Combat.legal_actions(combat)
    refute {:claim_potion_offer, 0} in actions
    assert {:discard_potion, 0} in actions

    {combat, _} = Combat.step(combat, {:discard_potion, 0})
    {combat, _} = Combat.step(combat, {:skip_potion_offer, 0})
    assert combat.state.potion_deck == [offer, first, first]
    assert PotionInventory.get(combat.state, "p").items == [second]
    assert PotionInventory.offers(combat.state, "p") == []
  end

  test "after victory a reward window accepts only potions with outside-combat timing" do
    outside = Potion.new("outside", body: Effect.heal("p", q(:hp, 2)), outside_combat: true)
    combat_only = Potion.new("combat", body: Effect.gain_energy("p", q(:energy, 1)))
    base = combat([outside, combat_only], limit: 2)
    state = PotionInventory.put_deck(base.state, [outside])
    {state, _} = PotionInventory.offer(state, "p", 1)
    state = State.put_actor(state, "e", Actor.new(:enemy, 0, 8))
    won = %{base | state: state, phase: :won}

    assert {:use_potion, 0} in Combat.legal_actions(won)
    refute {:use_potion, 1} in Combat.legal_actions(won)
    {won, _} = Combat.step(won, {:use_potion, 0})
    assert State.actor!(won.state, "p").hp == 5
    {won, _} = Combat.step(won, {:claim_potion_offer, 0})
    assert won.phase == :won
    assert Combat.legal_actions(won) == [{:use_potion, 1}]
  end

  test "outside-combat potion choices and reactions resolve after victory" do
    select =
      Spire.ChooseOption.new("p", [
        Effect.heal("p", q(:hp, 1)),
        Effect.gain_gold("p", q(:gold, 1))
      ])

    potion = Potion.new("choice", body: select, outside_combat: true)
    base = combat([potion, potion])
    trigger = Spire.Trigger.new(:healed, Effect.gain_gold("p", q(:gold, 3)), actor: "p")
    state = Spire.Reactions.register(base.state, "heal-reaction", trigger)
    won = %{base | state: put_in(state.actors["e"].hp, 0), phase: :won}

    {choosing, _} = Combat.step(won, {:use_potion, 0})
    assert {:choose_option, 0} in Combat.legal_actions(choosing)
    refute {:use_potion, 0} in Combat.legal_actions(choosing)

    {reacting, _} = Combat.step(choosing, {:choose_option, 0})
    assert [action = {:reaction, _}] = Combat.legal_actions(reacting)
    {done, _} = Combat.step(reacting, action)
    assert done.phase == :won
    assert State.actor!(done.state, "p").hp == 4
    assert State.actor!(done.state, "p").gold == 3
    assert Combat.legal_actions(done) == [{:use_potion, 0}]
  end

  test "competing HP-loss caps use the tightest remaining budget" do
    initial = combat([]).state
    {state, _} = Resolver.resolve(initial, Effect.lose_hp("p", q(:hp, 1)))
    state = Spire.HpLossCap.apply(state, "p", Spire.HpLossCap.new(q(:hp, 5)), 1)
    assert State.actor!(state, "p").hp_loss_cap_remaining == 4
    state = Spire.HpLossCap.apply(state, "p", Spire.HpLossCap.new(q(:hp, 2)), 1)
    assert State.actor!(state, "p").hp_loss_cap_remaining == 1
    state = Spire.HpLossCap.apply(state, "p", Spire.HpLossCap.new(q(:hp, 8)), 1)
    {done, _} = Resolver.resolve(state, Effect.lose_hp("p", q(:hp, 7)))
    assert State.actor!(done, "p").hp == 1
  end

  defp q(unit, amount), do: Quantity.literal(unit, amount)
end
