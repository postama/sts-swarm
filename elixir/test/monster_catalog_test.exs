defmodule Spire.MonsterCatalogTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, Combat, Encounter, EnemyIntent, State, Zones}
  alias Spire.Content.BoardGame.Cards.{Burn, Dazed, Slimed, VoidCard}
  alias Spire.Content.BoardGame.Monsters

  @cases Path.join(__DIR__, "fixtures/monster_catalog.json")
         |> File.read!()
         |> :json.decode()
         |> Map.fetch!("cases")

  test "the native registry and named replays cover the same unique keys" do
    assert Monsters.definitions() |> Enum.map(& &1.key) |> Enum.sort() ==
             @cases |> Enum.map(& &1["key"]) |> Enum.uniq() |> Enum.sort()
  end

  for {key, cases} <- Enum.group_by(@cases, & &1["key"]) do
    @tag :monster_replay
    test "#{key} uses the normal combat path with Python-coupled rolls" do
      enemy = Monsters.fetch!(unquote(key))
      encounter = Encounter.new("replay", [{enemy, 0}])

      for %{"seed" => seed, "frames" => [first | subsequent]} = replay <-
            unquote(Macro.escape(cases)) do
        {state, catalog} = initial(seed)
        initial = Encounter.combat(encounter, state, catalog, "p", hand_size: 1)
        {started, _} = initial |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.start()
        assert frame(started) == first

        rules_hp =
          Map.get_lazy(replay, "rules_hp", fn -> Enum.map(replay["frames"], & &1["hp"]) end)

        Enum.reduce(Enum.zip(subsequent, tl(rules_hp)), started, fn {expected, hp}, combat ->
          {next, _} = Combat.step(combat, :end_turn)
          next = finish_end_turn(next)
          assert frame(next) == %{expected | "hp" => hp}
          next
        end)
      end
    end
  end

  defp finish_end_turn(combat) do
    case Combat.legal_actions(combat) do
      [{kind, _} = action | _] when kind in [:reaction, :discard] ->
        {next, _} = Combat.step(combat, action)
        finish_end_turn(next)

      _ ->
        combat
    end
  end

  defp initial(seed) do
    cards = [Dazed.base(), Burn.base(), Slimed.base(), VoidCard.base()]

    copies =
      for card <- cards, index <- 1..10, into: %{} do
        {"#{card.key}/#{index}", card.key}
      end

    state =
      State.new(%{"p" => Actor.new(:player, 100, 100)}, seed)
      |> State.put_zones("p", Zones.new(supply: Enum.sort(Map.keys(copies))))

    {state, Catalog.new(cards, copies)}
  end

  defp frame(combat) do
    player = State.actor!(combat.state, "p")
    enemy = State.actor!(combat.state, "@enemy/0")
    zones = State.zones!(combat.state, "p")
    def_keys = &Enum.map(&1, fn copy -> Catalog.card!(combat.catalog, combat.state, copy).key end)

    %{
      "hp" => player.hp,
      "weak" => player.weak,
      "vulnerable" => player.vulnerable,
      "enemy_hp" => enemy.hp,
      "enemy_block" => enemy.block,
      "enemy_strength" => enemy.strength,
      "intent_hits" => EnemyIntent.hit_count(combat.state, "@enemy/0"),
      "face" => combat.state.die.face,
      "hand" => def_keys.(zones.hand),
      "draw_count" => length(zones.draw),
      "discard" => def_keys.(zones.discard),
      "end_turn" => :end_turn in Combat.legal_actions(combat)
    }
  end
end
