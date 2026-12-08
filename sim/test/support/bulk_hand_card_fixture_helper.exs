defmodule Spire.BulkHandCardFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardCost,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  def verify(module, name, options \\ []) do
    fixtures =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for ex <- fixtures["cases"] do
      keys = ex["held"] ++ ex["draw"] ++ ["discard"]

      filler =
        for key <- keys do
          cost = Map.get(ex["costs"], key, 0)

          Card.new(
            key,
            if(cost == -1, do: CardCost.x(), else: Quantity.literal(:energy, cost)),
            :skill,
            Program.sequence([]),
            retain: key == "keep"
          )
        end

      catalog =
        Catalog.new(
          module.definitions() ++ filler,
          Map.new(filler, &{&1.key, &1.key}) |> Map.put(ex["key"], ex["key"])
        )

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: ex["energy"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          ex["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [ex["key"] | ex["held"]],
            draw: ex["draw"],
            discard: ["discard"],
            draw_blocked: ex["blocked"],
            retained: Enum.filter(ex["held"], &(&1 == "remembered"))
          )
        )

      action = Action.play_card(ex["key"])
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      result = ex["after"]

      if Map.has_key?(result, "power_stacks") do
        assert Map.new(Map.get(done.powers, "p", %{}), fn {key, entry} -> {key, entry.stacks} end) ==
                 result["power_stacks"]
      end

      zones = State.zones!(done, "p")

      assert {zones.hand, zones.draw, zones.discard, zones.exhaust, zones.retained} ==
               {result["hand"], result["draw"], result["discard"], result["exhaust"],
                result["retained"]}

      assert State.actor!(done, "p").energy == result["energy"]
      assert TurnStats.get(done, "p").manual_discards == result["manual_discards"]
      assert done.rng.state == result["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
      preview = CardPlay.preview(initial, catalog, "p", action)

      if Keyword.get(options, :draw_exhaust, false) do
        if ex["draw"] == [] do
          assert preview == %{observation: State.observe(done), trace: trace}
        else
          assert preview.status == :requires_chance
          assert preview.blocked_effect.unknown_source
          assert preview.observation.zones["p"].hand == ex["held"]
          assert preview.observation.zones["p"].playing == [ex["key"]]
        end
      else
        if ex["blocked"] do
          assert preview == %{observation: State.observe(done), trace: trace}
        else
          assert preview.status == :requires_chance
          assert preview.observation.zones["p"].hand == Enum.filter(ex["held"], &(&1 == "keep"))
        end
      end
    end

    for c <- module.definitions() do
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
      assert Codec.decode_card(Codec.encode_card(c)) == c
    end

    length(fixtures["cases"])
  end
end
