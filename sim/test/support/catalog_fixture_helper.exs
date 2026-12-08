defmodule Spire.CatalogFixture do
  @moduledoc false
  import ExUnit.Assertions
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Codec, Program, Quantity, State, Zones}

  def verify(module, name) do
    fixtures =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- fixtures["cases"] do
      card = Enum.find(module.definitions(), &(&1.key == example["key"]))

      copies =
        Map.new(["idle", "draw-a", "discard-a", "discard-b"], &{&1, "idle"})
        |> Map.put(card.key, card.key)

      catalog = Catalog.new(module.definitions() ++ [idle], copies)
      before = example["before"]

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: Map.get(before, "energy", 3),
                miracles: Map.get(before, "miracles", 0),
                block: before["block"],
                strength: before["strength"],
                weak: before["weak"],
                vulnerable: Map.get(before, "player_vulnerable", 0)
              ),
            "e" =>
              Actor.new(
                :enemy,
                Map.get(before, "enemy_hp", 40),
                Map.get(before, "enemy_max_hp", 40),
                block: before["enemy_block"],
                weak: Map.get(before, "enemy_weak", 0),
                vulnerable: before["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [card.key, "idle"],
            draw: ["draw-a"],
            discard: ["discard-a", "discard-b"],
            draw_blocked: before["draw_blocked"]
          )
        )

      initial =
        case Map.get(before, "card_block_bonus", 0) do
          0 ->
            initial

          stacks ->
            power =
              Spire.Power.new("fixture-card-block-bonus", [],
                card_block_bonus: Quantity.as(:block, Quantity.power(:stacks))
              )

            elem(
              Spire.PowerChange.resolve(
                initial,
                Spire.PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, stacks))
              ),
              0
            )
        end

      action =
        Action.play_card(
          card.key,
          if(card.target == :enemy, do: "e", else: nil),
          Map.get(example, "x_energy")
        )

      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {next, trace} = CardPlay.play(initial, catalog, "p", action)
      after_case = example["after"]

      if Map.has_key?(after_case, "power_stacks"),
        do:
          assert(
            Map.new(Map.get(next.powers, "p", %{}), fn {key, entry} -> {key, entry.stacks} end) ==
              Map.get(after_case, "elixir_power_stacks", after_case["power_stacks"])
          )

      if Map.has_key?(after_case, "python_barricade") do
        with_block = put_in(next.actors["p"].block, 1)
        retains = Spire.Power.retained_on_reset(with_block, "p", :block) == 1
        assert retains == after_case["python_barricade"]
      end

      player = State.actor!(next, "p")

      if Map.has_key?(after_case, "hp_loss_cap_remaining") do
        expected = after_case["hp_loss_cap_remaining"]
        assert player.hp_loss_cap_remaining == if(expected == :null, do: nil, else: expected)
        assert player.hp_lost_this_turn == after_case["hp_lost_this_turn"]
      end

      enemy = State.actor!(next, "e")
      assert player.miracles == Map.get(after_case, "miracles", 0)
      assert player.vulnerable == Map.get(after_case, "player_vulnerable", 0)
      assert player.hp == Map.get(after_case, "player_hp", 10)

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {after_case["hp"], after_case["enemy_block"], after_case["vulnerable"]}

      assert enemy.weak == Map.get(after_case, "enemy_weak", 0)

      assert {player.strength, player.weak, player.energy, player.block} ==
               {after_case["strength"], after_case["weak"], after_case["energy"],
                after_case["block"]}

      zones = State.zones!(next, "p")

      if Map.has_key?(after_case, "draw_blocked"),
        do: assert(zones.draw_blocked == after_case["draw_blocked"])

      if Map.has_key?(after_case, "free_grants"),
        do: assert(zones.free_grants == after_case["free_grants"])

      assert zones.hand == after_case["hand"]
      assert zones.draw == after_case["draw"]
      assert zones.discard == after_case["discard"]
      assert zones.exhaust == Map.get(after_case, "exhaust", [])
      assert zones.powers == Map.get(after_case, "powers", [])
      assert zones.playing == []
      assert next.rng.state == after_case["rng_state"]
      preview = CardPlay.preview(initial, catalog, "p", action)

      if Map.get(preview, :status) == :requires_chance do
        assert preview.observation.actors == State.observe(next).actors
        assert preview.observation.zones["p"].playing == [card.key]
      else
        assert preview == %{observation: State.observe(next), trace: trace}
      end

      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert State.zones!(initial, "p").hand == [card.key, "idle"]
    end

    length(fixtures["cases"])
  end
end
