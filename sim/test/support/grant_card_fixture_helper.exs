defmodule Spire.GrantCardFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  def verify(module, power, name) do
    fixtures =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for ex <- fixtures["cases"] do
      kind = if ex["kind"] == "attack", do: :attack, else: :skill

      body =
        if kind == :attack,
          do:
            Program.hits(Target.relative(:self), [Target.relative(:target)], [
              Quantity.literal(:damage, 3)
            ]),
          else: Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 2))

      probe =
        Card.new("probe", Quantity.literal(:energy, 1), kind, body,
          target: if(kind == :attack, do: :enemy, else: :none)
        )

      catalog =
        Catalog.new(module.definitions() ++ [probe], %{
          "parent" => ex["key"],
          "one" => "probe",
          "two" => "probe"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6, block: ex["block"]),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["parent", "one", "two"]))

      state =
        if ex["preload"] > 0,
          do:
            elem(
              PowerChange.resolve(
                state,
                PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, ex["preload"]))
              ),
              0
            ),
          else: state

      parent = Action.play_card("parent")
      assert parent in CardPlay.legal_actions(state, catalog, "p") == ex["parent_legal"]
      assert ex["raw_python_parent_legal"] == not (ex["has_active_gate"] and ex["preload"] > 0)
      {state, _} = CardPlay.play(state, catalog, "p", parent)

      Enum.reduce(Enum.zip(["one", "two"], ex["after_probes"]), state, fn {copy, expected},
                                                                          state ->
        action = Action.play_card(copy, if(kind == :attack, do: "e", else: nil))

        {done, trace} =
          CardPlay.play(Codec.decode_state(Codec.encode_state(state)), catalog, "p", action)

        assert State.actor!(done, "e").hp == expected["hp"]
        assert State.actor!(done, "p").block == expected["block"]
        assert State.actor!(done, "p").energy == expected["energy"]
        assert (get_in(done.powers, ["p", power.key, :stacks]) || 0) == expected["stacks"]

        normalize = fn copies ->
          Enum.map(copies, &if(&1 == "parent", do: ex["key"], else: &1))
        end

        assert normalize.(State.zones!(done, "p").discard) == expected["discard"]
        assert normalize.(State.zones!(done, "p").hand) == expected["hand"]
        assert normalize.(State.zones!(done, "p").exhaust) == Map.get(expected, "exhaust", [])
        assert State.zones!(done, "p").playing == []
        assert done.card_copies == %{}
        assert TurnStats.get(done, "p").cards_played == expected["cards_played"]
        assert TurnStats.get(done, "p").attacks_played == expected["attacks_played"]

        assert CardPlay.preview(state, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        assert Codec.decode_state(Codec.encode_state(done)) == done
        done
      end)
    end

    length(fixtures["cases"])
  end
end
