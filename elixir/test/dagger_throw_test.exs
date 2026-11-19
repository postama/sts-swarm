defmodule Spire.DaggerThrowTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.DaggerThrow
  @fixtures __DIR__ |> Path.join("fixtures/dagger_throw.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "96 Python plays verify hits, post-draw selections, RNG and corrected cleanup order" do
    assert length(@fixtures["cases"]) == 96

    for example <- @fixtures["cases"] do
      key = example["key"]
      copies = Map.new(["old", "draw", "a", "b"], &{&1, "idle"}) |> Map.put(key, key)
      catalog = Catalog.new(DaggerThrow.definitions() ++ [idle()], copies)

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: 1,
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 30, 30,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key, "old"],
            draw: example["draw"],
            discard: ["a", "b"],
            draw_blocked: example["blocked"]
          )
        )

      action = Action.play_card(key, "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.zones!(waiting, "p").playing == [key]
      assert Choices.available(waiting) == Enum.map(example["results"], & &1["selected"])
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
      preview = CardPlay.preview(initial, catalog, "p", action)

      if example["blocked"] do
        assert preview == %{
                 status: :requires_choice,
                 observation: State.observe(waiting),
                 trace: trace
               }
      else
        assert preview.status == :requires_chance
        assert preview.observation.actors == State.observe(waiting).actors
      end

      for result <- example["results"] do
        {done, events} = Choices.resolve(waiting, result["selected"])

        assert Choices.preview(waiting, result["selected"]) == %{
                 observation: State.observe(done),
                 trace: events
               }

        zones = State.zones!(done, "p")
        assert zones.hand == result["hand"]
        assert zones.draw == result["draw"]
        assert zones.discard == result["discard"]
        assert Enum.sort(zones.discard) == Enum.sort(result["python_discard"])
        assert zones.playing == []

        assert {State.actor!(done, "e").hp, State.actor!(done, "e").block,
                State.actor!(done, "e").vulnerable} ==
                 {result["hp"], result["block"], result["vulnerable"]}

        assert State.actor!(done, "p").energy == result["energy"]
        assert State.actor!(done, "p").weak == result["weak"]
        assert done.rng.state == result["rng_state"]
        assert TurnStats.get(done, "p").manual_discards == result["manual_discards"]
        assert TurnStats.get(done, "p").discard_actions == 1
        assert TurnStats.get(done, "p").attacks_played == 1
      end
    end

    for card <- DaggerThrow.definitions() do
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "a lethal hit skips draw and discard; an empty blocked hand cannot discard the played card" do
    catalog =
      Catalog.new(DaggerThrow.definitions() ++ [idle()], %{
        "copy" => "BGDaggerThrow",
        "hidden" => "idle"
      })

    for {hp, blocked} <- [{1, false}, {10, true}] do
      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, hp, 10)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["copy"], draw: ["hidden"], draw_blocked: blocked)
        )

      action = Action.play_card("copy", "e")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      assert done.pending_choice == nil
      assert State.zones!(done, "p").draw == ["hidden"]
      assert State.zones!(done, "p").discard == ["copy"]
      assert TurnStats.get(done, "p").manual_discards == 0
      assert TurnStats.get(done, "p").discard_actions == 0

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      if hp == 1, do: assert(State.outcome(done) == :won)
    end
  end

  test "newly drawn Reflex can be discarded and shares its window with After Image" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "power" => "BGAfterImage",
        "dagger" => "BGDaggerThrow+",
        "reflex" => "BGReflex",
        "a" => "idle",
        "b" => "idle"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["power", "dagger"], draw: ["a", "b", "reflex"]))

    {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("power"))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("dagger", "e"))
    assert Choices.available(waiting) == [["reflex"]]
    {queued, _} = Choices.resolve(waiting, ["reflex"])
    assert State.zones!(queued, "p").discard == ["reflex", "dagger"]
    assert State.actor!(queued, "e").hp == 7
    assert length(Reactions.available(queued)) == 2
    block = Enum.find(queued.reactions.pending, &(&1.body.op == :gain_block))
    draw = Enum.find(queued.reactions.pending, &(&1.body.op == :draw))
    {blocked, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), block.id)
    {done, _} = Reactions.resolve(blocked, draw.id)
    assert State.actor!(done, "p").block == 1
    assert State.zones!(done, "p").hand == ["b", "a"]
    assert TurnStats.get(done, "p").discard_actions == 1
  end
end
