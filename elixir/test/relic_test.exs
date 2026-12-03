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
    assert State.actor!(combat.state, "p").strength == 1
    {combat, _} = Combat.step(combat, {:play, Spire.Action.play_card("a", "e")})
    assert State.actor!(combat.state, "e").hp == 6
    [{:reaction, id}] = Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert State.actor!(combat.state, "p").strength == 0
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

    use_calipers = {:use_relic, PowerChange.item_key(:relic, "BGCalipers")}
    refute use_calipers in Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, :end_turn)
    assert State.actor!(combat.state, "p").block == 0
    assert Spire.TurnStats.get(combat.state, "p").leftover_block == 3
    assert State.zones!(combat.state, "p").hand == ~w(c)
    [{:reaction, id}] = Combat.legal_actions(combat)
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert State.zones!(combat.state, "p").hand == ~w(c b)
    assert use_calipers in Combat.legal_actions(combat)
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    {combat, _} = Combat.step(combat, use_calipers)
    assert State.actor!(combat.state, "p").block == 3
    refute use_calipers in Combat.legal_actions(combat)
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

  test "Wrist Blade uses the original fixed cost for copies and keeps X and Shivs distinct" do
    owner = Target.relative(:self)
    target = Target.relative(:target)
    hit = Program.hits(owner, [target], [q(:damage, 1)])
    fixed = Spire.Card.new("fixed", q(:energy, 1), :attack, hit, target: :enemy)
    x = Spire.Card.new("x", Spire.CardCost.x(), :attack, hit, target: :enemy)
    cards = Catalog.new([fixed, x], %{"normal" => "fixed", "free" => "fixed", "x" => "x"})
    wrist = Spire.Content.BoardGame.Relics.fetch!("BGWristBlade")

    for {copy, x_energy, hp} <- [{"normal", nil, 8}, {"free", nil, 6}, {"x", 0, 8}] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 10, 10)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: [copy], free_grants: if(copy == "free", do: [copy], else: []))
        )
        |> Relic.install("p", wrist)

      replay = Spire.Content.BoardGame.Powers.DoubleAttack.definition()

      {state, _} =
        PowerChange.resolve(state, PowerChange.new(:apply_power, "p", replay, q(:count, 1)))

      {state, _} =
        Spire.CardPlay.play(state, cards, "p", Spire.Action.play_card(copy, "e", x_energy))

      assert State.actor!(state, "e").hp == hp
      assert Codec.decode_state(Codec.encode_state(state)) == state

      state = Spire.Shivs.put(state, "p", 1)
      {state, _} = Program.run(state, Spire.Shivs.use("p", "e"))
      assert State.actor!(state, "e").hp == hp - 2
    end
  end

  test "Tungsten Rod uses the party count to select the printed Block value" do
    relic = Spire.Content.BoardGame.Relics.fetch!("BGTungstenRod")

    actors = %{
      "p" => Actor.new(:player, 10, 10),
      "q" => Actor.new(:player, 10, 10),
      "e" => Actor.new(:enemy, 10, 10)
    }

    state = actors |> State.new() |> Relic.install("p", relic)
    state = Spire.Reactions.record(state, Spire.Event.new(:die_locked, "p", q(:die_face, 5)))
    [id] = Spire.Reactions.available(state)
    {state, _} = Spire.Reactions.resolve(state, id)
    assert State.actor!(state, "p").block == 1
    assert State.actor!(state, "q").block == 1
    assert State.actor!(state, "e").block == 0
  end

  test "Red Skull activates once per combat only after shuffling the draw pile" do
    relic = Spire.Content.BoardGame.Relics.fetch!("BGRed Skull")

    draw_card =
      Spire.Card.new(
        "draw",
        q(:energy, 0),
        :skill,
        Effect.draw(Target.relative(:self), q(:count, 1))
      )

    idle = Spire.Card.new("idle", q(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([draw_card, idle], %{"d" => "draw", "x" => "idle"})

    state =
      %{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)}
      |> State.new()
      |> State.put_zones("p", Zones.new(hand: ["d"], discard: ["x"]))
      |> Map.put(:die, %Spire.Die{initial: 1, face: 1, locked: true})

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        relics: [relic],
        phase: :play,
        turn: 1
      )

    use_red_skull = {:use_relic, PowerChange.item_key(:relic, relic.key)}
    refute use_red_skull in Combat.legal_actions(combat)

    {combat, _} = Combat.step(combat, {:play, Spire.Action.play_card("d")})
    assert Spire.CombatStats.get(combat.state, "p").shuffles == 1
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    assert use_red_skull in Combat.legal_actions(combat)

    {combat, _} = Combat.step(combat, use_red_skull)
    assert State.actor!(combat.state, "p").strength == 1
    refute use_red_skull in Combat.legal_actions(combat)
  end

  defp q(unit, amount), do: Quantity.literal(unit, amount)
end
