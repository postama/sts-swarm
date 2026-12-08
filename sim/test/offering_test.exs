defmodule Spire.OfferingTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    CombatStats,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Offering
  @fixtures __DIR__ |> Path.join("fixtures/offering.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "192 Python plays verify direct HP loss, capped Energy, draws and Exhaust" do
    assert length(@fixtures["cases"]) == 192

    for example <- @fixtures["cases"] do
      key = example["key"]
      copies = Map.new(example["draw"] ++ ["held", "a", "b"], &{&1, "idle"}) |> Map.put(key, key)
      catalog = Catalog.new(Offering.definitions() ++ [idle()], copies)

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, example["hp"], 10,
                energy: example["energy"],
                block: example["block"]
              ),
            "e" => Actor.new(:enemy, 20, 20)
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key, "held"],
            draw: example["draw"],
            discard: ["a", "b"],
            draw_blocked: example["blocked"]
          )
        )

      action = Action.play_card(key)
      {next, trace} = CardPlay.play(initial, catalog, "p", action)
      after_case = example["after"]
      actor = State.actor!(next, "p")

      assert {actor.hp, actor.block, actor.energy} ==
               {after_case["hp"], after_case["block"], after_case["energy"]}

      zones = State.zones!(next, "p")
      assert zones.hand == after_case["hand"]
      assert zones.draw == after_case["draw"]
      assert zones.discard == after_case["discard"]
      assert zones.exhaust == after_case["exhaust"]
      assert next.rng.state == after_case["rng_state"]
      assert CombatStats.get(next, "p").hp_lost == 1
      preview = CardPlay.preview(initial, catalog, "p", action)

      if example["blocked"] do
        assert preview == %{observation: State.observe(next), trace: trace}
      else
        assert preview.status == :requires_chance
        assert preview.observation.actors == State.observe(next).actors
        assert preview.observation.zones["p"].playing == [key]
      end

      assert Codec.decode_state(Codec.encode_state(next)) == next
    end

    for c <- Offering.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "lethal HP loss bypasses Block and stops Energy and draw before cleanup" do
    catalog =
      Catalog.new(Offering.definitions() ++ [idle()], %{
        "copy" => "BGOffering",
        "held" => "idle",
        "a" => "idle",
        "b" => "idle"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 1, 10, block: 4), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: ["copy", "held"], draw: ["a"], discard: ["b"]))

    {next, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
    assert State.outcome(next) == :lost
    assert {State.actor!(next, "p").block, State.actor!(next, "p").energy} == {4, 0}

    assert State.zones!(next, "p") ==
             Zones.new(hand: ["held"], draw: ["a"], discard: ["b"], exhaust: ["copy"])

    refute Enum.any?(trace, &(&1.op in [:gain_energy, :draw]))

    assert CardPlay.preview(initial, catalog, "p", Action.play_card("copy")) == %{
             observation: State.observe(next),
             trace: trace
           }

    assert @fixtures["lethal_python"]["hp"] == 0
    assert @fixtures["lethal_python"]["energy"] == 2
  end

  test "Offering enables Blood for Blood's shared HP-history discount and defers Dark Embrace until after printed draws" do
    for {key, count} <- [{"BGOffering", 3}, {"BGOffering+", 5}] do
      catalog =
        Catalog.new(
          Cards.definitions() ++ [idle()],
          Map.merge(
            %{"dark" => "BGDark Embrace", "offer" => key, "blood" => "BGBlood for Blood+"},
            Map.new(["a", "b", "c", "d", "e", "f"], &{&1, "idle"})
          )
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2, block: 4),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["dark", "offer", "blood"],
            draw: ["a", "b", "c", "d", "e", "f"],
            known_top: ["f", "e", "d", "c", "b", "a"]
          )
        )

      {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("dark"))
      refute Action.play_card("blood", "e") in CardPlay.legal_actions(initial, catalog, "p")
      {queued, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("offer"))

      assert State.zones!(queued, "p").hand == [
               "blood" | Enum.take(["f", "e", "d", "c", "b", "a"], count)
             ]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("offer")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      [id] = Reactions.available(queued)
      {state, _} = Reactions.resolve(queued, id)
      assert length(State.zones!(state, "p").hand) == count + 2
      assert Action.play_card("blood", "e") in CardPlay.legal_actions(state, catalog, "p")
      {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("blood", "e"))
      assert State.actor!(done, "p").energy == 2
      assert State.actor!(done, "p").block == 4
      assert State.actor!(done, "e").hp == 16
    end
  end
end
