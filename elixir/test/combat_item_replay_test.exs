defmodule Spire.CombatItemReplayTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Card, Catalog, Codec, Combat, Die, PotionInventory, Program, Quantity}
  alias Spire.{State, Zones}
  alias Spire.Content.BoardGame.Potions

  @fixture __DIR__ |> Path.join("fixtures/combat_items.json") |> File.read!() |> :json.decode()

  for {scenario, index} <- Enum.with_index(@fixture["potions"]) do
    @scenario scenario
    test "#{scenario["potion"]} matches the reference transition (#{index})" do
      combat = combat(@scenario["before"])
      assert {:use_potion, 0} in Combat.legal_actions(combat)
      {used, _} = Combat.step(combat, {:use_potion, 0})

      assert Codec.decode_combat(Codec.encode_combat(used)) == used

      final =
        case Combat.legal_actions(used) do
          [{:choose_enemy, "e"} = action] -> used |> Combat.step(action) |> elem(0)
          _ -> used
        end

      assert snapshot(final.state) == @scenario["after"]
      refute {:use_potion, 0} in Combat.legal_actions(final)
    end
  end

  defp combat(before) do
    cards =
      for key <- ~w(a b c d),
          do: Card.new(key, Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))

    state =
      %{
        "p" =>
          Actor.new(:player, before["hp"], 10,
            energy: before["energy"],
            block: before["block"],
            weak: before["weak"],
            vulnerable: before["vulnerable"]
          ),
        "e" =>
          Actor.new(:enemy, before["enemy_hp"], 12,
            weak: before["enemy_weak"],
            vulnerable: before["enemy_vulnerable"]
          )
      }
      |> State.new()
      |> State.put_zones("p", Zones.new(draw: before["draw"], hand: before["hand"]))
      |> PotionInventory.put(
        "p",
        PotionInventory.new(Enum.map(before["potions"], &Potions.fetch!/1))
      )

    state = %{state | die: %Die{initial: 1, face: 1, locked: true}}

    Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, phase: :play, turn: 1)
  end

  defp snapshot(state) do
    player = State.actor!(state, "p")
    enemy = State.actor!(state, "e")
    zones = State.zones!(state, "p")

    %{
      "hp" => player.hp,
      "block" => player.block,
      "energy" => player.energy,
      "weak" => player.weak,
      "vulnerable" => player.vulnerable,
      "enemy_hp" => enemy.hp,
      "enemy_weak" => enemy.weak,
      "enemy_vulnerable" => enemy.vulnerable,
      "hand" => zones.hand,
      "draw" => zones.draw,
      "potions" => Enum.map(PotionInventory.get(state, "p").items, & &1.key)
    }
  end
end
