defmodule Spire.JuggernautTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    PowerChange,
    Quantity,
    Reactions,
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  alias Spire.Content.BoardGame.Cards.Juggernaut

  @fixtures __DIR__
            |> Path.join("fixtures/juggernaut_power.json")
            |> File.read!()
            |> :json.decode()

  test "72 callbacks distinguish actual positive gains from Python's post-gain cap bug" do
    power = Powers.Juggernaut.definition()
    assert Powers.fetch!(power.key) == power
    assert length(@fixtures["cases"]) == 72
    assert Enum.any?(@fixtures["cases"], &(&1["python_targets"] != &1["targets"]))

    for ex <- @fixtures["cases"] do
      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, block: ex["block"], strength: 8, weak: 1),
          "e0" => Actor.new(:enemy, 100, 100, block: ex["enemy_block"], vulnerable: 1),
          "e1" => Actor.new(:enemy, 100, 100, block: ex["enemy_block"], vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new())

      {powered, _} =
        PowerChange.resolve(
          initial,
          PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, ex["stacks"]))
        )

      {queued, gain} =
        Resolver.resolve(powered, Effect.gain_block("p", Quantity.literal(:block, ex["amount"])))

      assert State.actor!(queued, "p").block == ex["block_after"]
      assert gain.block_gained == ex["block_after"] - ex["block"]

      if ex["targets"] == [] do
        assert Reactions.available(queued) == []
      else
        [id] = Reactions.available(queued)
        {waiting, trace} = Reactions.resolve(queued, id, combat: true)
        assert Reactions.preview(queued, id, combat: true) == Choices.result(waiting, trace)
        assert Choices.available(waiting) == Enum.map(ex["targets"], &"e#{&1}")

        for choice <- ex["outcomes"] do
          target = "e#{choice["target"]}"

          {done, trace} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target, combat: true)

          for {expected, i} <- Enum.with_index(choice["enemies"]) do
            actual = State.actor!(done, "e#{i}")

            assert {actual.hp, actual.block, actual.vulnerable} ==
                     {expected["hp"], expected["block"], 1}
          end

          assert State.actor!(done, "p").weak == 1
          refute Enum.any?(trace, &(&1.op == :hit))

          assert Choices.preview(waiting, target, combat: true) == %{
                   observation: State.observe(done),
                   trace: trace
                 }
        end
      end
    end
  end

  test "16 catalog plays compare costs, persistent Power cards and stack grants" do
    assert Spire.CatalogFixture.verify(Juggernaut, "juggernaut_card") == 16
    for c <- Juggernaut.definitions(), do: assert(Cards.fetch!(c.key) == c)
  end

  test "separate Dodge and Roll gains queue twice at 18 Block even though the printed body ends at 20" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGJuggernaut",
        "up" => "BGJuggernaut+",
        "roll" => "BGDodgeAndRoll+"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6, block: 18),
        "e0" => Actor.new(:enemy, 100, 100),
        "e1" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["base", "up", "roll"]))

    {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("up"))
    {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("roll"))
    assert Enum.filter(trace, &(&1.op == :gain_block)) |> Enum.map(& &1.block_gained) == [1, 1, 0]
    assert State.actor!(queued, "p").block == 20
    assert State.zones!(queued, "p").discard == ["roll"]
    assert length(queued.reactions.pending) == 2

    done =
      Enum.reduce(["e0", "e1"], queued, fn target, state ->
        [id | _] = Reactions.available(state)
        {waiting, _} = Reactions.resolve(state, id, combat: true, catalog: catalog)
        {next, _} = Choices.resolve(waiting, target, combat: true)
        next
      end)

    assert State.actor!(done, "e0").hp == 97
    assert State.actor!(done, "e1").hp == 97
    assert State.zones!(done, "p").powers == ["base", "up"]
    assert done.powers["p"]["BGJuggernaut"].stacks == 3
  end
end
