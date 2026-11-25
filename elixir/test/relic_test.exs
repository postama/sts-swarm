defmodule Spire.RelicTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, Combat, Effect, Power, PowerChange, Program}
  alias Spire.{Quantity, Relic, State, Target, Trigger, Zones}

  test "equipped relics share trigger windows, usage budgets and serialized action previews" do
    owner = Target.relative(:self)
    starter = Trigger.new(:combat_start, Effect.gain_block(owner, q(:block, 2)), actor: owner)
    manual = Relic.active(Effect.gain_energy(owner, q(:energy, 1)), max_per_combat: 2)
    relic = Relic.new("sample", Power.new("sample", [starter], active: manual))

    state =
      %{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)}
      |> State.new()
      |> State.put_zones("p", Zones.new())

    combat =
      Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])},
        relics: [relic]
      )

    {combat, _} = Combat.start(combat)
    [{:reaction, id}] = Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert State.actor!(combat.state, "p").block == 2
    assert State.zones!(combat.state, "p").powers == []

    source = PowerChange.item_key(:relic, "sample")
    action = {:use_relic, source}
    refute {:activate_power, source} in Combat.legal_actions(combat)
    assert action in Combat.legal_actions(combat)
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action

    preview = Combat.preview(combat, action)
    {combat, trace} = Combat.step(combat, action)
    assert preview.trace == trace
    assert preview.observation == Combat.observe(combat)
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    assert State.actor!(combat.state, "p").energy == 4

    {combat, _} = Combat.step(combat, :end_turn)
    assert action in Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, action)
    refute action in Combat.legal_actions(combat)

    {next_turn, _} = Combat.step(combat, :end_turn)
    refute action in Combat.legal_actions(next_turn)
  end

  test "passive bonuses and gain restrictions work through shared actions and codecs" do
    owner = Target.relative(:self)

    bonus =
      Power.new("bonus", [],
        turn_bonuses: [q(:energy, 1), q(:count, 1)],
        blocked_gains: [:gold, :potions]
      )

    relic = Relic.new("modifier", bonus)

    state =
      %{"p" => Actor.new(:player, 7, 10, gold: 3), "e" => Actor.new(:enemy, 10, 10)}
      |> State.new()
      |> State.put_zones("p", Zones.new())
      |> Relic.install("p", relic)

    potion = Spire.Potion.new("candidate", body: Effect.gain_energy(owner, q(:energy, 1)))
    state = Spire.PotionInventory.put_deck(state, [potion])
    assert {:blocked, ^state} = Spire.PotionInventory.gain(state, "p", potion)
    assert Spire.PotionInventory.offerable_count(state, "p", 1) == 0

    {state, gold} = Spire.Resolver.resolve(state, Effect.gain_gold("p", q(:gold, 5)))
    assert gold.gold_gained == 0
    assert State.actor!(state, "p").gold == 3
    assert Power.turn_bonus(state, "p", :count) == 1
    assert Codec.decode_state(Codec.encode_state(state)) == state

    combat = Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])})
    {combat, _} = Combat.start(combat)
    assert State.actor!(combat.state, "p").energy == 4
  end

  test "Akabeko increases every hit of exactly one completed Attack" do
    owner = Target.relative(:self)
    enemy = Target.relative(:target)
    hits = Program.hits(owner, [enemy], [q(:damage, 1), q(:damage, 1)])
    attack = Spire.Card.new("attack", q(:energy, 0), :attack, hits, target: :enemy)
    catalog = Catalog.new([attack], %{"a" => "attack", "b" => "attack"})

    state =
      %{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)}
      |> State.new()
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    state = %{state | die: %Spire.Die{initial: 1, face: 1, locked: true}}
    relic = Spire.Content.BoardGame.Relics.fetch!("BGAkabeko")

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        relics: [relic],
        phase: :play,
        turn: 1
      )

    {combat, _} = Combat.step(combat, {:use_relic, PowerChange.item_key(:relic, relic.key)})
    {combat, _} = Combat.step(combat, {:play, Spire.Action.play_card("a", "e")})
    assert State.actor!(combat.state, "e").hp == 6
    {combat, _} = Combat.step(combat, {:play, Spire.Action.play_card("b", "e")})
    assert State.actor!(combat.state, "e").hp == 4
  end

  test "Calipers preserves only leftover Block and Ring of the Serpent changes the normal draw" do
    cards =
      for key <- ~w(a b c), do: Spire.Card.new(key, q(:energy, 0), :skill, Program.sequence([]))

    catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))

    state =
      %{"p" => Actor.new(:player, 10, 10, block: 5), "e" => Actor.new(:enemy, 10, 10)}
      |> State.new()
      |> State.put_zones("p", Zones.new(draw: ~w(a b c)))

    state = %{state | die: %Spire.Die{initial: 1, face: 1, locked: true}}

    relics =
      Enum.map(["BGCalipers", "BGRing of the Serpent"], &Spire.Content.BoardGame.Relics.fetch!/1)

    attack = Effect.damage("p", q(:damage, 2))

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => attack},
        relics: relics,
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {combat, _} = Combat.step(combat, {:use_relic, PowerChange.item_key(:relic, "BGCalipers")})
    {combat, _} = Combat.step(combat, :end_turn)
    assert State.actor!(combat.state, "p").block == 3
    assert State.zones!(combat.state, "p").hand == ~w(c b)
    refute Map.has_key?(combat.state.powers["p"], "preserve_block_at_next_reset")
  end

  test "Prismatic Shard opens its own board while keeping the Defect board" do
    relic = Spire.Content.BoardGame.Relics.fetch!("BGPrismaticShard")

    for {board, expected, slots} <- [{nil, :prismatic, 2}, {:defect, :defect, 3}] do
      state = State.new(%{"p" => Actor.new(:player, 10, 10, orb_board: board)})
      state = Relic.install(state, "p", relic)
      actor = State.actor!(state, "p")
      assert actor.orb_board == expected
      assert actor.orb_slots == slots
    end
  end

  defp q(unit, amount), do: Quantity.literal(unit, amount)
end
