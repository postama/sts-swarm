defmodule Spire.AttachmentFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardAttachment,
    CardPlay,
    CardRef,
    Catalog,
    Codec,
    Condition,
    Effect,
    EnemyLayout,
    EnemySelection,
    Power,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  def power do
    own = Target.relative(:self)
    damage = Effect.damage(EnemySelection.row(own), Quantity.as(:damage, Quantity.power(:stacks)))

    alive =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    Power.new("generic-attachment", [
      Trigger.new(:actor_defeated, damage, actor: own, condition: alive)
    ])
  end

  def verify(name, module \\ nil) do
    fixture =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for ex <- fixture["cases"] do
      card =
        if module do
          Enum.find(module.definitions(), &(&1.key == ex["key"]))
        else
          own = Target.relative(:self)

          body =
            CardAttachment.new(
              own,
              CardRef.relative(:source),
              Target.relative(:target),
              power(),
              Quantity.literal(:damage, ex["damage"])
            )

          Card.new(ex["key"], Quantity.literal(:energy, 0), :skill, body, target: :enemy)
        end

      kill_body = Effect.damage(Target.relative(:target), Quantity.literal(:damage, 1))

      kill =
        Card.new(
          "kill",
          Quantity.literal(:energy, 0),
          :skill,
          kill_body,
          target: :enemy
        )

      catalog = Catalog.new([card, kill], %{card.key => card.key, "kill" => "kill"})

      enemies =
        for i <- 0..3, into: %{} do
          hp = if i == ex["target"], do: 1, else: ex["hp"]
          block = if i == ex["target"], do: 0, else: ex["block"]
          {"e#{i}", Actor.new(:enemy, hp, hp, block: block, vulnerable: 3)}
        end

      rows = Map.new(Enum.with_index(ex["rows"]), fn {row, i} -> {"e#{i}", row} end)

      initial =
        State.new(
          Map.put(enemies, "p", Actor.new(:player, 10, 10, energy: 6, strength: 8, weak: 1)),
          ex["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [card.key, "kill"]))

      initial = %{
        initial
        | enemy_layout: %EnemyLayout{
            rows: rows,
            bosses: if(ex["boss"] == :null, do: [], else: ["e#{ex["boss"]}"])
          }
      }

      target = "e#{ex["target"]}"
      action = Action.play_card(card.key, target)
      {attached, trace} = CardPlay.play(initial, catalog, "p", action)
      compare(attached, ex["attached"])
      assert State.zones!(attached, "p").attached == [card.key]

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(attached),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(attached)) == attached
      {killed, _} = CardPlay.play(attached, catalog, "p", Action.play_card("kill", target))
      done = settle(killed, catalog)
      compare(done, ex["after"])
      assert done.card_attachments == %{}
      assert State.zones!(done, "p").attached == []
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    length(fixture["cases"])
  end

  defp settle(state, catalog) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        preview = Reactions.preview(state, id, catalog: catalog, combat: true)

        {next, trace} =
          Reactions.resolve(Codec.decode_state(Codec.encode_state(state)), id,
            catalog: catalog,
            combat: true
          )

        assert preview == %{observation: State.observe(next), trace: trace}
        settle(next, catalog)
    end
  end

  defp compare(state, expected) do
    for i <- 0..3 do
      actor = State.actor!(state, "e#{i}")
      want = Enum.at(expected["enemies"], i)

      assert {actor.hp, actor.block, actor.vulnerable, Spire.Poison.count(state, "e#{i}")} ==
               {want["hp"], want["block"], want["vulnerable"], want["poison"]}
    end

    zones = State.zones!(state, "p")
    assert {zones.hand, zones.discard} == {expected["hand"], expected["discard"]}
    assert State.actor!(state, "p").energy == expected["energy"]
    assert State.actor!(state, "p").weak == expected["weak"]
    assert TurnStats.get(state, "p").cards_played == expected["cards_played"]
    assert TurnStats.get(state, "p").attacks_played == expected["attacks_played"]
    assert state.rng.state == expected["rng_state"]
  end
end
