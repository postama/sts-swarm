defmodule Spire.DefectCardsTest do
  use ExUnit.Case, async: true

  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Choices, Codec, Die, State, Zones}
  alias Spire.Content.BoardGame.Cards

  defp play(key, options) do
    card = Cards.fetch!(key)

    idle =
      Card.new("idle", Spire.Quantity.literal(:energy, 0), :skill, Spire.Program.sequence([]))

    copies = Map.new(1..5, &{"draw-#{&1}", idle.key}) |> Map.put("play", key)
    catalog = Catalog.new([card, idle], copies)
    orbs = Keyword.get(options, :orbs, [])
    roll = Keyword.get(options, :roll, 1)

    state =
      State.new(%{
        "p" =>
          Actor.new(:player, 10, 10,
            energy: 3,
            orb_slots: 3,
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
      })
      |> Map.put(:die, %Die{face: roll, initial: roll, locked: true})
      |> State.put_zones("p", Zones.new(hand: ["play"], draw: Map.keys(copies) -- ["play"]))

    action = Action.play_card("play", if(card.target == :enemy, do: "e"), options[:x])
    assert action in CardPlay.legal_actions(state, catalog, "p")
    assert Codec.decode_rule(Codec.encode_rule(card.body)) == card.body
    {next, _} = CardPlay.play(state, catalog, "p", action)
    choose(next)
  end

  defp choose(%{pending_choice: nil} = state), do: state

  defp choose(state) do
    [first | _] = state.pending_choice.candidates
    {next, _} = Choices.resolve(state, first)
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
end
