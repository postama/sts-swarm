defmodule Spire.RowPowerFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Actor,
    Choices,
    Codec,
    EnemyLayout,
    Event,
    Power,
    PowerChange,
    Quantity,
    Reactions,
    State,
    Zones
  }

  def verify(power, name, event) do
    fixture =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for ex <- fixture["cases"] do
      actors =
        Map.new(
          0..3,
          &{"e#{&1}",
           Actor.new(:enemy, 100, 100, block: ex["block"], vulnerable: ex["vulnerable"])}
        )
        |> Map.put(
          "p",
          Actor.new(:player, 10, 10, energy: 3, strength: ex["strength"], weak: ex["weak"])
        )

      held = for index <- 1..Map.get(ex, "hand_size", 0)//1, do: "held-#{index}"

      initial =
        State.new(actors, ex["seed"])
        |> State.put_zones("p", Zones.new(hand: held))
        |> EnemyLayout.put_row("e2", 1)
        |> EnemyLayout.put_row("e3", 1)
        |> EnemyLayout.put_boss("e3")

      {powered, _} =
        PowerChange.resolve(
          initial,
          PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, ex["stacks"]))
        )

      queued = Reactions.record(powered, Event.new(event, "p", Quantity.literal(:count, 1)))
      [id] = Reactions.available(queued)
      {waiting, trace} = Reactions.resolve(queued, id, combat: true)
      assert Reactions.preview(queued, id, combat: true) == Choices.result(waiting, trace)
      assert Choices.available(waiting) == Enum.map(ex["targets"], &"e#{&1}")

      outcomes =
        if ex["choices"] == [],
          do: [%{"target" => nil, "after" => ex["after_trigger"]}],
          else: ex["choices"]

      for choice <- outcomes do
        target = if is_nil(choice["target"]), do: nil, else: "e#{choice["target"]}"

        {done, trace} =
          if target,
            do:
              Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target,
                combat: true
              ),
            else: {waiting, []}

        for {enemy, i} <- Enum.with_index(choice["after"]["enemies"]) do
          actual = State.actor!(done, "e#{i}")

          assert {actual.hp, actual.block, actual.vulnerable} ==
                   {enemy["hp"], enemy["block"], enemy["vulnerable"]}
        end

        assert State.actor!(done, "p").weak == choice["after"]["weak"]
        refute Enum.any?(trace, &(&1.op == :hit))

        if target do
          assert Choices.preview(waiting, target, combat: true) == %{
                   observation: State.observe(done),
                   trace: trace
                 }
        else
          assert done.pending_choice == nil
        end

        assert done.rng.state == choice["after"]["rng_state"]
        assert done.powers["p"][power.key].stacks == ex["stacks"]
      end
    end

    assert Power.mechanics(%{power | key: "unfamiliar"}) == Power.mechanics(power)
    length(fixture["cases"])
  end
end
