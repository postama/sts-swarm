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

  defp q(unit, amount), do: Quantity.literal(unit, amount)
end
