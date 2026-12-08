defmodule Spire.DefectCardsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardEconomy,
    CardMove,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    Die,
    Effect,
    EnemyLayout,
    Orbs,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards

  defp play(key, options \\ []) do
    {state, catalog, action} = prepare(key, options)
    assert action in CardPlay.legal_actions(state, catalog, "p")
    {next, _} = CardPlay.play(state, catalog, "p", action)
    choose(next)
  end

  defp prepare(key, options) do
    card = Cards.fetch!(key)

    idle =
      Card.new("idle", Spire.Quantity.literal(:energy, 0), :skill, Spire.Program.sequence([]))

    powers =
      for index <- Range.new(1, options[:powers] || 0, 1), do: "power-#{index}"

    power =
      Card.new("power", Spire.Quantity.literal(:energy, 0), :power, Spire.Program.sequence([]))

    copies =
      Map.new(1..5, &{"draw-#{&1}", idle.key})
      |> Map.put("play", key)
      |> Map.merge(Map.new(powers, &{&1, power.key}))

    paid =
      Card.new("paid", Spire.Quantity.literal(:energy, 2), :skill, Spire.Program.sequence([]))

    variable = Card.new("variable", Spire.CardCost.x(), :skill, Spire.Program.sequence([]))
    dazed = Cards.Dazed.base()

    copies =
      Map.merge(copies, %{
        "discard-free" => "idle",
        "discard-paid" => "paid",
        "hand-variable" => "variable",
        "hand-paid" => "paid",
        "supply" => dazed.key
      })

    catalog = Catalog.new([card, idle, power, paid, variable, dazed], copies)
    orbs = Keyword.get(options, :orbs, [])
    roll = Keyword.get(options, :roll, 1)

    state =
      State.new(
        %{
          "p" =>
            Actor.new(:player, 10, 10,
              energy: Keyword.get(options, :energy, 3),
              orb_slots: Keyword.get(options, :orb_slots, 3),
              orbs: orbs,
              block: options[:block] || 0,
              strength: options[:strength] || 0,
              weak: options[:weak] || 0
            ),
          "e" =>
            Actor.new(:enemy, Keyword.get(options, :hp, 20), 40,
              block: Keyword.get(options, :enemy_block, 0),
              vulnerable: options[:vulnerable] || 0
            )
        },
        options[:seed] || 0
      )
      |> Map.put(:die, %Die{face: roll, initial: roll, locked: true})
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["play" | options[:hand] || []],
          draw: Enum.map(1..5, &"draw-#{&1}"),
          powers: powers,
          discard: options[:discard] || [],
          supply: ["supply"]
        )
      )

    action = Action.play_card("play", if(card.target == :enemy, do: "e"), options[:x])
    assert Codec.decode_rule(Codec.encode_rule(card.body)) == card.body
    {state, catalog, action}
  end

  defp choose(%{pending_choice: nil} = state), do: state

  defp choose(state) do
    pending = state.pending_choice

    choice =
      if is_struct(pending.spec, Spire.ChooseCards),
        do: Enum.take(pending.candidates, pending.minimum),
        else: hd(pending.candidates)

    {next, _} = Choices.resolve(state, choice)
    choose(next)
  end

  test "Defect base and upgraded attacks, Block, draw, and Energy resolve through CardPlay" do
    for {key, options, hp, block, energy, drawn} <- [
          {"BGStrike_B", [], 19, 0, 2, 0},
          {"BGStrike_B+", [], 19, 0, 3, 0},
          {"BGDefend_B", [], 20, 1, 2, 0},
          {"BGDefend_B+", [], 20, 2, 2, 0},
          {"BGLeap", [], 20, 2, 2, 0},
          {"BGLeap+", [], 20, 3, 2, 0},
          {"BGSkim", [], 20, 0, 2, 3},
          {"BGSkim+", [], 20, 0, 2, 4},
          {"BGMelter", [enemy_block: 5], 18, 0, 2, 0},
          {"BGMelter+", [enemy_block: 5], 17, 0, 2, 0},
          {"BGSweepingBeam", [], 19, 0, 2, 1},
          {"BGSweepingBeam+", [], 18, 0, 2, 1},
          {"BGSunder", [hp: 5], 0, 0, 3, 0},
          {"BGSunder+", [hp: 8], 1, 0, 0, 0},
          {"BGDoubleEnergy", [], 20, 0, 4, 0},
          {"BGDoubleEnergy+", [], 20, 0, 6, 0}
        ] do
      state = play(key, options)
      assert State.actor!(state, "e").hp == hp, key
      assert State.actor!(state, "p").block == block, key
      assert State.actor!(state, "p").energy == energy, key
      assert length(State.zones!(state, "p").hand) == drawn, key
    end
  end

  test "the shared die gates the base debuffs while upgrades ignore its face" do
    for face <- 1..6 do
      assert State.actor!(play("BGBeamCell", roll: face), "e").vulnerable ==
               if(face <= 3, do: 1, else: 0)

      assert State.actor!(play("BGBeamCell+", roll: face), "e").vulnerable == 1

      assert State.actor!(play("BGGoForTheEyes", roll: face), "e").weak ==
               if(face >= 4, do: 1, else: 0)

      assert State.actor!(play("BGGoForTheEyes+", roll: face), "e").weak == 1
    end
  end

  test "shared Python fixture generator agrees on basic Defect resource transitions" do
    fixture = Path.join([__DIR__, "fixtures", "defect_basic.json"])

    for [key, strength, weak, vulnerable, enemy_block, block, hp, final_block, energy] <-
          :json.decode(File.read!(fixture))["cases"] do
      state =
        play(key,
          hp: 40,
          strength: strength,
          weak: weak,
          vulnerable: vulnerable,
          enemy_block: enemy_block,
          block: block
        )

      assert State.actor!(state, "e").hp == hp, key
      assert State.actor!(state, "p").block == final_block, key
      assert State.actor!(state, "p").energy == energy, key
    end
  end

  test "Channel card upgrades preserve order, cost, and physical destinations" do
    for {key, options, orbs, hp, block, draws, destination} <- [
          {"BGZap", [], [:lightning], 20, 0, 0, :discard},
          {"BGZap+", [], [:lightning], 20, 0, 0, :discard},
          {"BGDarkness", [], [:dark], 20, 0, 0, :discard},
          {"BGDarkness+", [], [:dark], 20, 0, 0, :discard},
          {"BGBallLightning", [], [:lightning], 19, 0, 0, :discard},
          {"BGBallLightning+", [], [:lightning], 18, 0, 0, :discard},
          {"BGColdSnap", [], [:frost], 18, 0, 0, :discard},
          {"BGColdSnap+", [], [:frost], 17, 0, 0, :discard},
          {"BGCoolheaded", [], [:frost], 20, 0, 0, :discard},
          {"BGCoolheaded+", [], [:frost], 20, 0, 1, :discard},
          {"BGGlacier", [], [:frost], 20, 2, 0, :discard},
          {"BGGlacier+", [], [:frost], 20, 3, 0, :discard},
          {"BGDoomAndGloom", [], [:dark], 18, 0, 0, :discard},
          {"BGDoomAndGloom+", [], [:dark], 17, 0, 0, :discard},
          {"BGRainbow", [], [:dark, :frost, :lightning], 20, 0, 0, :exhaust},
          {"BGRainbow+", [], [:dark, :frost, :lightning], 20, 0, 0, :discard},
          {"BGTempest", [x: 2], [:lightning, :lightning], 20, 0, 0, :exhaust},
          {"BGTempest+", [x: 1], [:lightning, :lightning], 20, 0, 0, :exhaust},
          {"BGReinforcedBody", [x: 2], [], 20, 3, 0, :discard},
          {"BGReinforcedBody+", [x: 2], [], 20, 4, 0, :discard}
        ] do
      state = play(key, options)
      zones = State.zones!(state, "p")
      assert State.actor!(state, "p").orbs == orbs, key
      assert State.actor!(state, "e").hp == hp, key
      assert State.actor!(state, "p").block == block, key
      assert length(zones.hand) == draws, key
      assert "play" in Map.fetch!(zones, destination), key
    end
  end

  test "Orb and Power reads use the current typed quantities" do
    orbs = [:frost, :lightning, :lightning]

    for {key, options, hp, block, energy, drawn} <- [
          {"BGBarrage", [orbs: orbs], 17, 0, 2, 0},
          {"BGBarrage+", [orbs: orbs], 16, 0, 2, 0},
          {"BGBlizzard", [orbs: orbs], 18, 0, 2, 0},
          {"BGBlizzard+", [orbs: orbs], 17, 0, 2, 0},
          {"BGThunderStrike", [orbs: orbs], 12, 0, 0, 0},
          {"BGThunderStrike+", [orbs: orbs], 8, 0, 0, 0},
          {"BGCompileDriver", [orbs: orbs], 19, 0, 2, 2},
          {"BGCompileDriver+", [orbs: orbs], 18, 0, 2, 2},
          {"BGChargeBattery", [orbs: orbs], 20, 2, 3, 0},
          {"BGChargeBattery+", [orbs: [:frost]], 20, 3, 2, 0},
          {"BGStack", [orbs: orbs], 20, 3, 2, 0},
          {"BGStack+", [], 20, 1, 2, 0},
          {"BGForceField", [powers: 1], 20, 3, 1, 0},
          {"BGForceField+", [powers: 4], 20, 4, 3, 0},
          {"BGMeteorStrike", [powers: 2], 10, 0, 0, 0},
          {"BGMeteorStrike+", [powers: 3], 8, 0, 1, 0},
          {"BGStreamline", [powers: 1], 17, 0, 2, 0},
          {"BGStreamline+", [powers: 2], 16, 0, 3, 0}
        ] do
      state = play(key, options)
      assert State.actor!(state, "e").hp == hp, key
      assert State.actor!(state, "p").block == block, key
      assert State.actor!(state, "p").energy == energy, key
      assert length(State.zones!(state, "p").hand) == drawn, key
    end
  end

  test "Defect cards exercise Evoke, die Channel, slot growth and public transfers" do
    for {key, options, orbs, slots, hp, block, hand_count} <- [
          {"BGDualcast", [orbs: [:lightning]], [], 3, 16, 0, 0},
          {"BGDualcast+", [orbs: [:frost]], [], 3, 20, 2, 0},
          {"BGMultiCast", [orbs: [:dark], x: 0], [:dark], 3, 20, 0, 0},
          {"BGMultiCast+", [orbs: [:dark], x: 0], [], 3, 17, 0, 0},
          {"BGChaos", [roll: 6], [:dark], 3, 20, 0, 0},
          {"BGChaos+", [roll: 4], [:frost], 3, 20, 0, 0},
          {"BGReprogram", [orbs: [:lightning]], [], 3, 20, 0, 0},
          {"BGReprogram+", [orbs: [:frost]], [], 3, 20, 0, 0},
          {"BGHyperbeam", [orbs: [:dark]], [], 3, 15, 0, 0},
          {"BGHyperbeam+", [orbs: [:dark]], [], 3, 13, 0, 0},
          {"BGCapacitor", [orbs: [:dark]], [:dark], 5, 20, 0, 0},
          {"BGCapacitor+", [orbs: [:dark]], [:dark], 6, 20, 0, 0},
          {"BGFTL", [], [], 3, 19, 0, 1},
          {"BGFTL+", [], [], 3, 18, 0, 1},
          {"BGHologram", [], [], 3, 20, 1, 0},
          {"BGHologram+", [], [], 3, 20, 1, 0},
          {"BGSeek", [], [], 3, 20, 0, 1},
          {"BGSeek+", [], [], 3, 20, 0, 2}
        ] do
      state = play(key, options)
      assert State.actor!(state, "p").orbs == orbs, key
      assert State.actor!(state, "p").orb_slots == slots, key
      assert State.actor!(state, "e").hp == hp, key
      assert State.actor!(state, "p").block == block, key
      assert length(State.zones!(state, "p").hand) == hand_count, key
    end
  end

  test "Recursion Evokes a chosen Orb before restoring its type" do
    for key <- ["BGRecursion", "BGRecursion+"] do
      state = play(key, orbs: [:lightning])
      assert State.actor!(state, "p").orbs == [:lightning]
      assert State.actor!(state, "e").hp == 18
    end
  end

  test "Fission pays out the captured Orb count after removal or Evoking" do
    for {key, hp, block} <- [{"BGFission", 20, 0}, {"BGFission+", 18, 1}] do
      state = play(key, orbs: [:lightning, :frost])
      assert State.actor!(state, "p").orbs == []
      assert State.actor!(state, "p").block == block
      assert State.actor!(state, "p").energy == 5
      assert State.actor!(state, "e").hp == hp
      assert length(State.zones!(state, "p").hand) == 2
      assert State.zones!(state, "p").exhaust == ["play"]
    end
  end

  test "Amplify stays in play and increases the Dark Evoke base independently of Power count" do
    for {key, hp} <- [{"BGAmplify", 13}, {"BGAmplify+", 11}] do
      state = play(key, orbs: [:dark])
      assert State.zones!(state, "p").powers == ["play"]

      {done, _} =
        Spire.Program.run(state, Spire.Orbs.evoke("p", Spire.Quantity.literal(:count, 1)))

      assert State.actor!(done, "e").hp == hp
    end
  end

  test "Consume and its Orb Evoke Power resolves through CardPlay" do
    for key <- ["BGConsume", "BGConsume+"] do
      state = play(key, orbs: [:dark])

      {done, _} =
        Spire.Program.run(state, Spire.Orbs.evoke("p", Spire.Quantity.literal(:count, 1)))

      assert State.actor!(done, "e").hp == 15
    end
  end

  test "Defragment and its Orb passive Power resolves through CardPlay" do
    for {key, ethereal} <- [{"BGDefragment", true}, {"BGDefragment+", false}] do
      state = play(key, orbs: [:frost])
      assert Cards.fetch!(key).ethereal == ethereal
      rule = Spire.Orbs.new(:orb_passive, "p", :frost, Spire.Quantity.literal(:count, 1))
      {done, _} = Spire.Program.run(state, rule)
      assert State.actor!(done, "p").block == 2
    end
  end

  test "Static Discharge and its Lightning passive Power resolves through CardPlay" do
    for {key, hp} <- [{"BGStaticDischarge", 18}, {"BGStaticDischarge+", 17}] do
      state = play(key, orbs: [:lightning])
      rule = Spire.Orbs.new(:orb_passive, "p", :lightning, Spire.Quantity.literal(:count, 1))
      {done, _} = Spire.Program.run(state, rule)
      assert State.actor!(done, "e").hp == hp
    end
  end

  test "Electrodynamics and its chosen-row Lightning Power resolves through CardPlay" do
    for {key, orbs} <- [{"BGElectrodynamics", 2}, {"BGElectrodynamics+", 3}] do
      state = play(key)
      assert State.actor!(state, "p").orbs == List.duplicate(:lightning, orbs)
      assert state.powers["p"]["BGElectroPower"].stacks == 1
    end
  end

  defp resolve_window(state, event) do
    state =
      Spire.Reactions.record(
        state,
        Spire.Event.new(event, "p", Spire.Quantity.literal(:count, 1))
      )

    [reaction] = Spire.Reactions.available(state)
    {done, _} = Spire.Reactions.resolve(state, reaction)
    choose(done)
  end

  test "Loop and its selected passive Power resolves through CardPlay" do
    for {key, block} <- [{"BGLoop", 1}, {"BGLoop+", 2}] do
      state = play(key, orbs: [:frost])
      done = resolve_window(state, :turn_end)
      assert State.actor!(done, "p").block == block
      assert State.actor!(done, "p").orbs == [:frost]
    end
  end

  test "Storm and its start-turn Lightning Power resolves through CardPlay" do
    for {key, orbs} <- [{"BGStorm", 1}, {"BGStorm+", 2}] do
      state = play(key)
      assert State.actor!(state, "p").orbs == []
      done = resolve_window(state, :turn_start)
      assert State.actor!(done, "p").orbs == List.duplicate(:lightning, orbs)
    end
  end

  test "Fusion and its Energy Up Power resolves through CardPlay" do
    for {key, energy} <- [{"BGFusion", 1}, {"BGFusion+", 2}] do
      state = play(key)
      assert State.actor!(state, "p").energy == energy
      assert State.actor!(resolve_window(state, :turn_start), "p").energy == energy + 1
    end
  end

  test "Machine Learning and its start-turn draw Power resolves through CardPlay" do
    for key <- ["BGMachineLearning", "BGMachineLearning+"] do
      state = play(key)
      done = resolve_window(state, :turn_start)
      assert length(State.zones!(done, "p").hand) == 1
    end
  end

  test "Equilibrium and its temporary Retain Power resolves through CardPlay" do
    for {key, block, stacks} <- [{"BGEquilibrium", 3, 1}, {"BGEquilibrium+", 4, 2}] do
      state = play(key)
      assert State.actor!(state, "p").block == block
      assert state.powers["p"]["BGTemporaryRetainCardsPower"].stacks == stacks
    end
  end

  test "discard costs and supplied Dazes use the printed physical card locations" do
    for {key, hp, block, hand, discard} <- [
          {"BGAllForOne", 18, 0, ["discard-free"], ["discard-paid", "play"]},
          {"BGAllForOne+", 17, 0, ["discard-free"], ["discard-paid", "play"]},
          {"BGScrape", 18, 0, ["discard-free"], ["discard-paid", "play"]},
          {"BGScrape+", 17, 0, ["discard-free"], ["discard-paid", "play"]},
          {"BGClaw", 18, 0, [], ["discard-paid", "discard-free", "play"]},
          {"BGClaw+", 16, 0, [], ["discard-paid", "discard-free", "play"]},
          {"BGSteamBarrier", 20, 2, [], ["discard-paid", "discard-free", "play"]},
          {"BGSteamBarrier+", 20, 3, [], ["discard-paid", "discard-free", "play"]}
        ] do
      state = play(key, discard: ["discard-paid", "discard-free"])
      assert State.actor!(state, "e").hp == hp, key
      assert State.actor!(state, "p").block == block, key
      assert State.zones!(state, "p").hand == hand, key
      assert State.zones!(state, "p").discard == discard, key
    end

    for {key, energy, drawn, discard} <- [
          {"BGTURBO", 5, 0, ["supply"]},
          {"BGTURBO+", 6, 0, ["supply"]},
          {"BGOverclock", 3, 2, ["supply", "play"]},
          {"BGOverclock+", 3, 3, ["supply", "play"]}
        ] do
      state = play(key)
      assert State.actor!(state, "p").energy == energy, key
      assert length(State.zones!(state, "p").hand) == drawn, key
      assert State.zones!(state, "p").discard == discard, key
      assert State.zones!(state, "p").supply == [], key
    end
  end

  test "Recycle exhausts the chosen copy and distinguishes fixed cost from X" do
    for {key, copy, energy} <- [
          {"BGRecycle", "hand-paid", 4},
          {"BGRecycle", "hand-variable", 4},
          {"BGRecycle+", "hand-paid", 5},
          {"BGRecycle+", "hand-variable", 6}
        ] do
      state = play(key, hand: [copy])
      assert State.actor!(state, "p").energy == energy
      assert State.zones!(state, "p").exhaust == [copy]
    end
  end

  test "Claw2 installs a combat bonus for its card trait" do
    for {key, hp} <- [{"BGClaw2", 19}, {"BGClaw2+", 18}] do
      state = play(key)
      assert State.actor!(state, "e").hp == hp
      assert state.powers["p"]["ClawDamage"].stacks == 1

      bonus = fn card ->
        Spire.Power.card_bonus(state, "p", Spire.CardFilter.traits(card), :damage)
      end

      assert bonus.(Cards.fetch!("BGClaw2+")) == 1
      assert bonus.(Cards.fetch!("BGClaw+")) == 0
    end
  end

  test "Echo Form grants one Attack or Skill repeat on the next turn" do
    for {key, ethereal} <- [{"BGEchoForm", true}, {"BGEchoForm+", false}] do
      state = play(key)
      assert Cards.fetch!(key).ethereal == ethereal
      refute Map.has_key?(state.powers["p"], "EchoFormRepeat")

      next = resolve_window(state, :turn_start)
      strike = Cards.fetch!("BGStrike_B")
      {spent, 1, traces} = Spire.PowerChange.consume_replay(next, "p", strike)
      assert traces != []
      refute Map.has_key?(spent.powers["p"], "EchoFormRepeat")
    end
  end

  test "new Heatsinks waits for completion and only draws on a later Power" do
    for {key, draws} <- [{"BGHeatsinks", 2}, {"BGHeatsinks+", 3}] do
      state = play(key)
      assert State.zones!(state, "p").hand == []
      [activate] = Spire.Reactions.available(state)
      {active, _} = Spire.Reactions.resolve(state, activate)
      assert State.zones!(active, "p").hand == []
      assert length(State.zones!(resolve_window(active, :power_played), "p").hand) == draws
    end
  end

  test "Core Surge clears tokens before applying player Weak to the hit" do
    for {key, hp} <- [{"BGCoreSurge", 17}, {"BGCoreSurge+", 16}] do
      state = play(key, weak: 2)
      assert State.actor!(state, "p").weak == 0
      assert State.actor!(state, "e").hp == hp
      assert Cards.fetch!(key).retain
    end
  end

  test "Buffer enters play with one or two charges and Exhausts on the last prevented loss" do
    for {key, charges} <- [{"BGBuffer", 1}, {"BGBuffer+", 2}] do
      state = play(key)
      assert State.zones!(state, "p").powers == ["play"]
      assert state.hp_loss_guards["p"] == [%{card: "play", remaining: charges}]
      hit = Spire.Effect.damage("p", Spire.Quantity.literal(:damage, 2))

      {done, _} =
        Spire.Program.run(
          state,
          Spire.Program.repeat(Spire.Quantity.literal(:count, charges), hit)
        )

      assert State.actor!(done, "p").hp == 10
      assert State.zones!(done, "p").powers == []
      assert State.zones!(done, "p").exhaust == ["play"]
    end
  end

  defp interaction(copies, zones, actor_options \\ []) do
    definitions = copies |> Map.values() |> Enum.uniq() |> Enum.map(&Cards.fetch!/1)
    catalog = Catalog.new(definitions, copies)

    state =
      State.new(%{
        "p" =>
          Actor.new(:player, 10, 10, Keyword.merge([energy: 6, orb_slots: 3], actor_options)),
        "e" => Actor.new(:enemy, 50, 50)
      })
      |> Map.put(:die, %Die{face: 1, initial: 1, locked: true})
      |> State.put_zones("p", Zones.new(zones))

    {state, catalog}
  end

  defp play_copy(state, catalog, copy, target \\ nil, x \\ nil) do
    action = Action.play_card(copy, target, x)
    assert action in CardPlay.legal_actions(state, catalog, "p")
    {state, trace} = CardPlay.play(state, catalog, "p", action)
    {choose(state), trace}
  end

  test "Electrodynamics and Loop choose rows while Defragment, Static Discharge, Consume and Amplify use their own Orb timings" do
    copies = %{
      "electro" => "BGElectrodynamics",
      "loop" => "BGLoop",
      "static" => "BGStaticDischarge",
      "defrag" => "BGDefragment+",
      "consume" => "BGConsume+",
      "amplify" => "BGAmplify"
    }

    {state, catalog} =
      interaction(copies, [hand: Map.keys(copies)], orb_slots: 4, orbs: [:dark, :frost])

    actors =
      Map.merge(
        state.actors,
        Map.new(["neighbor", "other", "boss"], &{&1, Actor.new(:enemy, 50, 50)})
      )

    state = %{state | actors: actors, enemy_layout: EnemyLayout.new(actors)}

    state =
      state
      |> EnemyLayout.put_row("other", 1)
      |> EnemyLayout.put_row("boss", 2)
      |> EnemyLayout.put_boss("boss")

    state =
      Enum.reduce(["electro", "loop", "static"], state, fn copy, state ->
        elem(play_copy(state, catalog, copy), 0)
      end)

    {state, _} = Resolver.resolve(state, Effect.gain_energy("p", Quantity.literal(:energy, 6)))

    state =
      Enum.reduce(["defrag", "consume", "amplify"], state, fn copy, state ->
        elem(play_copy(state, catalog, copy), 0)
      end)

    assert length(State.zones!(state, "p").powers) == 6

    {evoking, _} = Program.run(state, Orbs.evoke("p", Quantity.literal(:count, 1)))
    {targeting, _} = Choices.resolve(evoking, 2)
    assert targeting.pending_choice.spec.scope == :enemy_row
    {lightning_evoked, _} = Choices.resolve(targeting, "e")

    assert Enum.map(["e", "neighbor", "other", "boss"], &State.actor!(lightning_evoked, &1).hp) ==
             [47, 47, 50, 47]

    {evoking, _} = Program.run(state, Orbs.evoke("p", Quantity.literal(:count, 1)))
    {targeting, _} = Choices.resolve(evoking, 0)
    assert targeting.pending_choice.spec.scope == :enemy
    {state, _} = Choices.resolve(targeting, "other")
    assert State.actor!(state, "other").hp == 37

    enemies = ["e", "neighbor", "other", "boss"]
    rules = Map.new(enemies, &{&1, Program.sequence([])})
    combat = Combat.new(state, catalog, "p", enemies, rules, phase: :play, turn: 1)
    {ending, _} = Combat.step(combat, :end_turn)
    loop = Enum.find(ending.state.reactions.pending, &String.starts_with?(&1.trigger, "@power/"))
    {selecting, _} = Combat.step(ending, {:reaction, loop.id})
    {targeting, _} = Combat.step(selecting, {:choose_option, 1})
    assert targeting.state.pending_choice.spec.scope == :enemy_row
    {after_loop, _} = Combat.step(targeting, {:choose_enemy, "e"})

    assert Enum.map(enemies, &State.actor!(after_loop.state, &1).hp) == [47, 47, 37, 47]

    [frost | _] = Reactions.available(after_loop.state)
    {after_frost, _} = Combat.step(after_loop, {:reaction, frost})
    assert State.actor!(after_frost.state, "p").block == 2

    [lightning | _] = Reactions.available(after_frost.state)
    {targeting, _} = Combat.step(after_frost, {:reaction, lightning})
    {after_lightning, _} = Combat.step(targeting, {:choose_enemy, "other"})
    assert Enum.map(enemies, &State.actor!(after_lightning.state, &1).hp) == [47, 47, 34, 44]
  end

  test "Buffer depletes once, triggering Feel No Pain and Dark Embrace without spending Wraith Form's loss budget" do
    copies = %{
      "buffer" => "BGBuffer",
      "pain" => "BGFeel No Pain+",
      "embrace" => "BGDark Embrace+",
      "wraith" => "BGWraithForm",
      "draw" => "BGStrike_B"
    }

    {state, catalog} =
      interaction(copies, hand: ["pain", "embrace", "wraith", "buffer"], draw: ["draw"])

    state =
      Enum.reduce(["pain", "embrace", "wraith", "buffer"], state, fn copy, state ->
        elem(play_copy(state, catalog, copy), 0)
      end)

    damage = Effect.lose_hp("p", Quantity.literal(:hp, 5))
    {guarded, trace} = Resolver.resolve(state, damage)
    assert trace.hp_loss_prevention.prevented == 1
    assert State.actor!(guarded, "p").hp_loss_cap_remaining == 1
    assert State.zones!(guarded, "p").exhaust == ["buffer"]

    reactions = Reactions.available(guarded)
    assert length(reactions) == 2

    triggered =
      Enum.reduce(reactions, guarded, fn reaction, current ->
        elem(Reactions.resolve(current, reaction, catalog: catalog), 0)
      end)

    assert State.actor!(triggered, "p").block == 1
    assert State.zones!(triggered, "p").hand == ["draw"]

    {capped, trace} = Resolver.resolve(triggered, damage)
    assert trace.hp_lost == 1
    assert State.actor!(capped, "p").hp_loss_cap_remaining == 0
    assert {_, %{hp_lost: 0}} = Resolver.resolve(capped, damage)
    assert Reactions.available(capped) == []
  end

  test "exhausting Buffer immediately changes Power-count costs and Dark Evoke" do
    copies = %{
      "buffer" => "BGBuffer",
      "meteor" => "BGMeteorStrike",
      "force" => "BGForceField",
      "streamline" => "BGStreamline"
    }

    {state, catalog} =
      interaction(copies, [hand: ["buffer", "meteor"], discard: ["force", "streamline"]],
        energy: 6,
        orbs: [:dark]
      )

    {buffed, _} = play_copy(state, catalog, "buffer")
    {depleted, _} = Resolver.resolve(buffed, Effect.lose_hp("p", Quantity.literal(:hp, 1)))

    for {copy, before, after_cost} <- [{"meteor", 4, 5}, {"force", 2, 3}, {"streamline", 1, 2}] do
      assert CardEconomy.current_cost(buffed, "p", copy, catalog) == before
      assert CardEconomy.current_cost(depleted, "p", copy, catalog) == after_cost
    end

    meteor = Action.play_card("meteor", "e")
    assert meteor in CardPlay.legal_actions(buffed, catalog, "p")
    refute meteor in CardPlay.legal_actions(depleted, catalog, "p")

    for {state, hp} <- [{buffed, 46}, {depleted, 47}] do
      {evoked, _} = Program.run(state, Orbs.evoke("p", Quantity.literal(:count, 1)))
      assert State.actor!(evoked, "e").hp == hp
    end
  end

  test "discard-cost cards apply live discounts, forget hand grants and exclude Unplayable cards" do
    for {key, damage, block, recovers?} <- [
          {"BGAllForOne", 2, 0, true},
          {"BGScrape", 2, 0, true},
          {"BGClaw", 1, 0, false},
          {"BGSteamBarrier", 0, 1, false}
        ],
        {source, discounted} <- [
          {"BGEstablishment+", "BGMeteorStrike"},
          {"BGBulletTime", "BGStrike_B"},
          {"BGMadness", "BGStrike_B"}
        ],
        top <- ["discounted", "status", "curse", "dynamic"] do
      copies = %{
        "check" => key,
        "source" => source,
        "discounted" => discounted,
        "dynamic" => "BGStreamline",
        "power-a" => "BGLoop",
        "power-b" => "BGLoop",
        "status" => "BGDazed",
        "curse" => "BGPain"
      }

      held = if source == "BGEstablishment+", do: ["discounted"], else: []

      {state, catalog} =
        interaction(copies,
          hand: ["source", "check", "discounted"],
          retained: held,
          powers: ["power-a", "power-b"],
          discard: ["status", "curse"] -- [top]
        )

      {state, _} = play_copy(state, catalog, "source")
      state = if source == "BGEstablishment+", do: resolve_window(state, :turn_start), else: state
      assert CardEconomy.current_cost(state, "p", "discounted", catalog) == 0

      {state, _} = CardMove.resolve(state, CardMove.new("p", "discounted", :hand, :discard))

      if source != "BGMadness",
        do: assert(CardEconomy.current_cost(state, "p", "discounted", catalog) > 0)

      zones = State.zones!(state, "p")

      state =
        State.put_zones(state, "p", %{zones | discard: List.delete(zones.discard, top) ++ [top]})

      target = if key == "BGSteamBarrier", do: nil, else: "e"
      {next, _} = play_copy(state, catalog, "check", target)
      zones = State.zones!(next, "p")
      assert zones.hand == if(recovers? and top == "dynamic", do: ["dynamic"], else: [])

      assert State.actor!(next, "e").hp ==
               50 - damage - if(key == "BGClaw" and top == "dynamic", do: 1, else: 0)

      assert State.actor!(next, "p").block ==
               block + if(key == "BGSteamBarrier" and top == "dynamic", do: 1, else: 0)
    end
  end

  test "Echo Form's copy completes before FTL and only the copy gets the first-play draw" do
    {state, catalog} =
      interaction(
        %{
          "echo" => "BGEchoForm",
          "ftl" => "BGFTL",
          "draw" => "BGStrike_B",
          "leave" => "BGDefend_B"
        },
        hand: ["echo", "ftl"],
        draw: ["leave", "draw"]
      )

    {state, _} = play_copy(state, catalog, "echo")
    state = state |> Reactions.reset_turn() |> resolve_window(:turn_start)
    {done, trace} = play_copy(state, catalog, "ftl", "e")
    assert State.actor!(done, "e").hp == 48
    assert State.zones!(done, "p").hand == ["draw"]
    assert State.zones!(done, "p").draw == ["leave"]
    assert Quantity.evaluate(Quantity.turn_stat("p", :cards_played), done) == 2

    assert Enum.find_index(trace, &(&1.op == :draw)) <
             Enum.find_index(trace, &(&1.op == :original_resumed))
  end

  test "Echo Form reuses Multi-Cast's paid X and Fission recalculates after its copy removes the Orbs" do
    for {key, orbs, x, energy, damage, block, drawn, destination} <- [
          {"BGMultiCast", [:lightning, :lightning], 2, 1, 8, 0, [], :discard},
          {"BGFission+", [:frost, :lightning], nil, 5, 2, 1, ["draw-b", "draw-a"], :exhaust}
        ] do
      copies = %{
        "echo" => "BGEchoForm",
        "skill" => key,
        "draw-a" => "BGDefend_B",
        "draw-b" => "BGDefend_B"
      }

      {state, catalog} =
        interaction(copies, [hand: ["echo", "skill"], draw: ["draw-a", "draw-b"]], orbs: orbs)

      {state, _} = play_copy(state, catalog, "echo")
      state = state |> Reactions.reset_turn() |> resolve_window(:turn_start)
      {done, _} = play_copy(state, catalog, "skill", nil, x)
      player = State.actor!(done, "p")
      assert {player.energy, player.block, player.orbs} == {energy, block, []}
      assert State.actor!(done, "e").hp == 50 - damage
      assert State.zones!(done, "p").hand == drawn
      assert Map.fetch!(State.zones!(done, "p"), destination) == ["skill"]
      assert Quantity.evaluate(Quantity.turn_stat("p", :cards_played), done) == 2
    end
  end

  test "projected lethal revival is spent after Buffer, without rewinding HP-loss accounting" do
    state = play("BGBuffer")
    revival = Spire.Power.new("revival", [], lethal_revival: Spire.Quantity.literal(:hp, 2))
    {state, _} = Spire.PowerChange.install_item(state, "p", :potion, "revival", revival)
    assert Codec.decode_state(Codec.encode_state(state)) == state
    loss = Spire.Effect.lose_hp("p", Spire.Quantity.literal(:hp, 20))

    {guarded, blocked} = Spire.Resolver.resolve(state, loss)
    assert blocked.hp_loss_prevention.card == "play"
    refute Map.has_key?(blocked, :lethal_revival)

    {revived, fatal} = Spire.Resolver.resolve(guarded, loss)
    assert fatal.lethal_revival.restored_hp == 2
    refute fatal.defeated
    assert fatal.hp_lost == 10
    assert State.actor!(revived, "p").hp == 2
    assert State.actor!(revived, "p").hp_lost_this_turn == 10
    assert Spire.PowerChange.sources(revived, "p") == []

    {defeated, fatal} = Spire.Resolver.resolve(revived, loss)
    assert fatal.defeated
    assert State.outcome(defeated) == :lost
  end

  defp orb_fixture do
    [__DIR__, "fixtures", "defect_orbs.json"] |> Path.join() |> File.read!() |> :json.decode()
  end

  test "the public catalog contains each frozen Defect definition and both versions survive exchange" do
    definition_list = Enum.filter(Cards.definitions(), &(&1.character == :defect))
    keys = Enum.map(definition_list, & &1.key) |> Enum.sort()
    assert keys == orb_fixture()["inventory_keys"]

    catalog = Catalog.new(definition_list, %{})
    assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog

    for key <-
          ~w(BGAmplifyPower BGElectroPower BGLoopPower BGOrbEndOfTurnPower BGOrbEvokePower BGStaticDischargePower BGStormPower) do
      assert Spire.Content.BoardGame.Powers.fetch!(key).key == key
    end
  end

  test "Orb replays agree with Python on legality and public resource transitions" do
    fixture = orb_fixture()
    types = %{"frost" => :frost, "dark" => :dark, "lightning" => :lightning}

    for row <- fixture["cases"] do
      key = row["card"]
      orbs = Enum.map(row["orbs"], &Map.fetch!(types, &1))
      label = inspect({key, orbs, row["energy"], row["x"]})

      {initial, catalog, action} =
        prepare(key,
          hp: 40,
          energy: row["energy"],
          orb_slots: fixture["orb_slots"],
          orbs: orbs,
          x: if(is_integer(row["x"]), do: row["x"]),
          seed: fixture["seed"]
        )

      actions = CardPlay.legal_actions(initial, catalog, "p")
      assert action in actions == row["playable"], label

      assert Enum.sort(for legal <- actions, is_integer(legal.x_energy), do: legal.x_energy) ==
               row["legal_x"],
             label

      done =
        if row["playable"] do
          {next, _} = CardPlay.play(initial, catalog, "p", action)
          assert Codec.decode_state(Codec.encode_state(next)) == next
          choose(next)
        else
          initial
        end

      visible = State.observe(done)
      player = visible.actors["p"]
      zones = visible.zones["p"]
      expected = row["after"]
      relevant_keys = fn copies -> Enum.map(copies, &if(&1 == "play", do: key, else: &1)) end

      assert Enum.map(player.orbs, &Atom.to_string/1) == expected["orbs"], label
      assert visible.actors["e"].hp == expected["hp"], label
      assert player.energy == expected["energy"], label
      assert player.block == expected["block"], label
      assert relevant_keys.(zones.hand) == expected["hand"], label
      assert relevant_keys.(zones.discard) == expected["discard"], label
      assert relevant_keys.(zones.exhaust) == expected["exhaust"], label
      assert zones.draw_count == expected["draw_count"], label
      assert done.rng.state == expected["rng"], label
      refute Map.has_key?(zones, :draw)
    end
  end
end
