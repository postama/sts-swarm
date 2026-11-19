defmodule Spire.CombatStatsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    CombatStats,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/combat_hp.json") |> File.read!() |> :json.decode()
  defp state(block \\ 0),
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: block),
        "e" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", Zones.new())

  test "18 Python cases distinguish actual HP loss from blocked damage and healing" do
    for example <- @fixtures["cases"] do
      initial = state(example["block"])

      loss =
        if example["kind"] == "damage",
          do: Effect.damage("p", Quantity.literal(:damage, example["amount"])),
          else: Effect.lose_hp("p", Quantity.literal(:hp, example["amount"]))

      rule = Program.sequence([loss, Effect.heal("p", Quantity.literal(:hp, 3))])
      {next, trace} = Program.run(initial, rule)
      assert CombatStats.get(next, "p").hp_lost == example["lost"]
      assert CombatStats.get(next, "p").hp_lost > 0 == example["lost_flag"]
      assert State.actor!(next, "p").hp == example["hp"]
      assert State.actor!(next, "p").block == example["after_block"]
      assert Program.preview(initial, rule) == %{observation: State.observe(next), trace: trace}
      assert Codec.decode_state(Codec.encode_state(next)) == next
    end
  end

  test "combat history accumulates actual loss and survives turn reset and healing" do
    rule =
      Program.sequence([
        Effect.lose_hp("p", Quantity.literal(:hp, 2)),
        Effect.heal("p", Quantity.literal(:hp, 2)),
        Effect.lose_hp("p", Quantity.literal(:hp, 1)),
        Effect.heal("p", Quantity.literal(:hp, 1))
      ])

    {next, _} = Program.run(state(), rule)
    assert State.actor!(next, "p").hp == 10
    assert Quantity.evaluate(Quantity.combat_stat("p", :hp_lost), next) == 3
    assert Quantity.combat_stat("p", :hp_lost).unit == :hp
    reset = Reactions.reset_turn(next)
    assert CombatStats.get(reset, "p").hp_lost == 3
    combat = Combat.new(reset, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])})
    {started, _} = Combat.start(combat)
    assert CombatStats.get(started.state, "p").hp_lost == 0
  end

  test "actor histories stay separate and damage HP-loss facts are not double counted" do
    {next, _} =
      Program.run(
        state(5),
        Program.sequence([
          Effect.damage("e", Quantity.literal(:damage, 2)),
          Effect.damage("p", Quantity.literal(:damage, 2))
        ])
      )

    assert CombatStats.get(next, "e").hp_lost == 2
    assert CombatStats.get(next, "p").hp_lost == 0

    bad =
      Codec.encode_state(next)
      |> :json.decode()
      |> put_in(["payload", "combat_stats", "e", "hp_lost"], -1)

    assert_raise ArgumentError, fn ->
      Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
    end
  end
end
