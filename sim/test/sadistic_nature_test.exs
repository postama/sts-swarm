defmodule Spire.SadisticNatureTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    EnemyLayout,
    Poison,
    PowerChange,
    Quantity,
    Reactions,
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  alias Spire.Content.BoardGame.Cards.SadisticNature
  @fixtures __DIR__ |> Path.join("fixtures/sadistic_power.json") |> File.read!() |> :json.decode()
  @operations %{
    "weak" => :apply_weak,
    "vulnerable" => :apply_vulnerable,
    "poison" => :apply_poison
  }

  defp token_effect(resource, target, count) do
    unit = if resource == "poison", do: :poison, else: String.to_existing_atom(resource)
    apply(Effect, Map.fetch!(@operations, resource), [target, Quantity.literal(unit, count)])
  end

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id, combat: true)
        drain(next)
    end
  end

  test "216 callback cases compare recipients, actual new tokens, caps, Block and one scaled damage effect" do
    power = Powers.Sadistic.definition()
    assert Powers.fetch!(power.key) == power
    assert length(@fixtures["cases"]) == 216

    for ex <- @fixtures["cases"] do
      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, strength: 8, weak: 1),
          "e0" => Actor.new(:enemy, 100, 100, block: ex["block"]),
          "e1" => Actor.new(:enemy, 100, 100, block: ex["block"])
        })
        |> State.put_zones("p", Zones.new())

      target = "e#{ex["target"]}"

      {initial, _} =
        Resolver.resolve(initial, token_effect(ex["resource"], target, ex["initial_count"]))

      {powered, _} =
        PowerChange.resolve(
          initial,
          PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, ex["stacks"]))
        )

      {queued, application} =
        Resolver.resolve(powered, token_effect(ex["resource"], target, ex["amount"]))

      assert length(Reactions.available(queued)) == if(application.change > 0, do: 1, else: 0)

      if application.change > 0 do
        [id] = Reactions.available(queued)

        {done, trace} =
          Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id, combat: true)

        damage = Enum.filter(trace, &(&1.op == :damage))
        assert length(damage) == 1
        assert hd(damage).target == target
        assert hd(damage).amount == ex["stacks"] * application.change

        assert Reactions.preview(queued, id, combat: true) == %{
                 observation: State.observe(done),
                 trace: trace
               }
      end

      done = drain(queued)

      for {expected, i} <- Enum.with_index(ex["after"]) do
        actual = State.actor!(done, "e#{i}")

        assert {actual.hp, actual.block, actual.weak, actual.vulnerable,
                Poison.count(done, "e#{i}")} ==
                 {expected["hp"], expected["block"], expected["weak"], expected["vulnerable"],
                  expected["poison"]}
      end

      assert State.actor!(done, "p").weak == 1
      assert done.rng.state == ex["rng_state"]
    end
  end

  test "printed 0-cost plays verify base/upgrade grants and physical Power placement" do
    for {key, expected_stacks} <- [{"BGSadistic Nature", 1}, {"BGSadistic Nature+", 2}] do
      card = Cards.fetch!(key)
      assert card.cost == Quantity.literal(:energy, 0)
      catalog = Catalog.new(SadisticNature.definitions(), %{"sn" => key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 0),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["sn"]))

      {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("sn"))
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").powers == ["sn"]
      assert done.powers["p"]["BGSadisticPower"].stacks == expected_stacks
    end

    for c <- SadisticNature.definitions(), do: assert(Cards.fetch!(c.key) == c)
  end

  test "Shockwave finishes both row debuffs and Exhaust before reactions damage captured recipients" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGSadistic Nature",
        "up" => "BGSadistic Nature+",
        "wave" => "BGShockwave+"
      })

    actors =
      Map.new(0..3, &{"e#{&1}", Actor.new(:enemy, 20, 20, block: 2)})
      |> Map.put("p", Actor.new(:player, 10, 10, energy: 6))
      |> Map.put("e0", Actor.new(:enemy, 20, 20, block: 2, weak: 2, vulnerable: 3))

    initial =
      State.new(actors)
      |> State.put_zones("p", Zones.new(hand: ["base", "up", "wave"]))
      |> EnemyLayout.put_row("e2", 1)
      |> EnemyLayout.put_row("e3", 1)
      |> EnemyLayout.put_boss("e3")

    {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("up"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("wave"))
    {queued, _} = Choices.resolve(waiting, "e0", combat: true)
    assert Enum.all?(0..3, &(State.actor!(queued, "e#{&1}").hp == 20))
    assert State.zones!(queued, "p").exhaust == ["wave"]
    assert length(queued.reactions.pending) == 5
    done = drain(Codec.decode_state(Codec.encode_state(queued)))
    assert Enum.map(0..3, &State.actor!(done, "e#{&1}").hp) == [19, 13, 20, 13]
    assert State.actor!(done, "e0").vulnerable == 3
    assert State.actor!(done, "e0").weak == 3
    assert State.zones!(done, "p").powers == ["base", "up"]
    assert done.powers["p"]["BGSadisticPower"].stacks == 3
  end

  test "player debuffs do not trigger; shared Poison scarcity counts only the one new token" do
    power = Powers.Sadistic.definition()

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e0" => Actor.new(:enemy, 20, 20),
        "e1" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", Zones.new())

    {initial, _} =
      Resolver.resolve(initial, Effect.apply_poison("e1", Quantity.literal(:poison, 29)))

    {powered, _} =
      PowerChange.resolve(
        initial,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 2))
      )

    {player, _} = Resolver.resolve(powered, Effect.apply_weak("p", Quantity.literal(:weak, 2)))
    assert Reactions.available(player) == []

    {queued, _} =
      Resolver.resolve(player, Effect.apply_poison("e0", Quantity.literal(:poison, 3)))

    done = drain(queued)
    assert State.actor!(done, "e0").hp == 18
    assert State.actor!(done, "e1").hp == 20
    assert {Poison.count(done, "e0"), Poison.count(done, "e1")} == {1, 29}
    {capped, _} = Resolver.resolve(done, Effect.apply_poison("e0", Quantity.literal(:poison, 3)))
    assert Reactions.available(capped) == []
  end

  test "captured recipients and stack counts survive Power removal, while defeated recipients are skipped" do
    power = Powers.Sadistic.definition()

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e0" => Actor.new(:enemy, 2, 20),
        "e1" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", Zones.new())

    {powered, _} =
      PowerChange.resolve(
        initial,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 2))
      )

    {queued, _} = Resolver.resolve(powered, Effect.apply_weak("e0", Quantity.literal(:weak, 1)))

    {removed, _} =
      PowerChange.resolve(
        queued,
        PowerChange.new(:remove_power, "p", power, Quantity.literal(:count, 2))
      )

    [id] = Reactions.available(removed)
    {alive, _} = Reactions.resolve(removed, id, combat: true)
    assert State.actor!(alive, "e0").hp == 0
    assert State.actor!(alive, "e1").hp == 20
    {killed, _} = Resolver.resolve(removed, Effect.damage("e0", Quantity.literal(:damage, 2)))

    {skipped, trace} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(killed)), id, combat: true)

    assert Enum.any?(trace, &(&1.op == :reaction_skipped))
    refute Enum.any?(trace, &(&1.op == :damage))
    assert State.actor!(skipped, "e1").hp == 20
  end
end
