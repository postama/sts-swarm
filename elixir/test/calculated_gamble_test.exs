defmodule Spire.CalculatedGambleTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.CalculatedGamble

  @fixtures __DIR__
            |> Path.join("fixtures/calculated_gamble.json")
            |> File.read!()
            |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp initial(seed \\ 0),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)},
        seed
      )

  test "96 Python plays agree on whole-hand replacement, Exhaust, RNG and retention cleanup" do
    assert length(@fixtures["cases"]) == 96

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(example["hand"] ++ example["draw"] ++ example["discard"], &{&1, "idle"})
        |> Map.put(key, key)

      catalog = Catalog.new(CalculatedGamble.definitions() ++ [idle()], copies)

      state =
        initial(example["seed"])
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key | example["hand"]],
            draw: example["draw"],
            discard: example["discard"],
            retained: example["hand"],
            draw_blocked: example["blocked"]
          )
        )

      action = Action.play_card(key)
      {next, trace} = CardPlay.play(state, catalog, "p", action)
      result = example["after"]
      zones = State.zones!(next, "p")
      assert zones.hand == result["hand"]
      assert zones.draw == result["draw"]
      assert zones.discard == result["discard"]
      assert zones.exhaust == result["exhaust"]
      assert zones.retained == result["retained"]
      assert State.actor!(next, "p").energy == result["energy"]
      assert next.rng.state == result["rng_state"]
      assert TurnStats.get(next, "p").manual_discards == result["manual_discards"]
      assert TurnStats.get(next, "p").discard_actions == if(example["hand"] == [], do: 0, else: 1)
      assert next.pending_choice == nil
      assert Codec.decode_state(Codec.encode_state(next)) == next
      preview = CardPlay.preview(state, catalog, "p", action)

      if example["blocked"] or example["hand"] == [] do
        assert preview == %{observation: State.observe(next), trace: trace}
      else
        assert preview.status == :requires_chance
        assert preview.observation.zones["p"].hand == []
        assert preview.observation.zones["p"].playing == [key]
        assert preview.observation.zones["p"].discard == example["discard"] ++ example["hand"]
      end
    end

    for card <- CalculatedGamble.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "nonempty Gamble triggers After Image through the shared action fact, documenting Python's omission" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "power" => "BGAfterImage",
        "gamble" => "BGCalculatedGamble",
        "held" => "idle",
        "draw" => "idle"
      })

    state =
      initial()
      |> State.put_zones(
        "p",
        Zones.new(hand: ["power", "gamble", "held"], draw: ["draw"], known_top: ["draw"])
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("power"))
    {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("gamble"))

    assert CardPlay.preview(state, catalog, "p", Action.play_card("gamble")) == %{
             observation: State.observe(queued),
             trace: trace
           }

    assert @fixtures["after_image_python"]["block"] == 0
    assert @fixtures["after_image_python"]["manual_discards"] == 1
    [id] = Reactions.available(queued)
    {next, _} = Reactions.resolve(queued, id)
    assert State.actor!(next, "p").block == 1
    assert State.zones!(next, "p").hand == ["draw"]
    assert State.zones!(next, "p").discard == ["held"]
    assert State.zones!(next, "p").exhaust == ["gamble"]
  end

  test "printed draw completes before Reflex, Tactician, After Image and later Exhaust windows" do
    catalog =
      Catalog.new(Cards.definitions() ++ [idle()], %{
        "dark" => "BGDark Embrace",
        "image" => "BGAfterImage",
        "gamble" => "BGCalculatedGamble",
        "reflex" => "BGReflex",
        "tactician" => "BGTactician",
        "a" => "idle",
        "b" => "idle",
        "c" => "idle",
        "d" => "idle",
        "e" => "idle",
        "f" => "idle"
      })

    # Start with enough Energy to play both setup Powers.
    state =
      initial()
      |> State.put_actor("p", Actor.new(:player, 10, 10, energy: 3))
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["dark", "image", "gamble", "reflex", "tactician"],
          draw: ["a", "b", "c", "d", "e", "f"]
        )
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("image"))
    {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("gamble"))
    assert State.zones!(queued, "p").hand == ["f", "e"]
    assert State.zones!(queued, "p").discard == ["reflex", "tactician"]
    assert State.zones!(queued, "p").exhaust == ["gamble"]
    assert length(Reactions.available(queued)) == 3
    tac = Enum.find(queued.reactions.pending, &(&1.body.op == :sequence))

    reflex =
      Enum.find(
        queued.reactions.pending,
        &(&1.body.op == :draw and &1.body.amount == Quantity.literal(:count, 2))
      )

    image = Enum.find(queued.reactions.pending, &(&1.body.op == :gain_block))
    {state, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), tac.id)
    {state, _} = Reactions.resolve(state, reflex.id)
    {state, _} = Reactions.resolve(state, image.id)
    [first] = Reactions.available(state)
    {state, _} = Reactions.resolve(state, first)
    [second] = Reactions.available(state)
    {done, _} = Reactions.resolve(state, second)
    assert State.zones!(done, "p").hand == ["f", "e", "d", "c", "b", "a"]
    assert State.zones!(done, "p").exhaust == ["gamble", "tactician"]
    assert State.actor!(done, "p").energy == 2
    assert State.actor!(done, "p").block == 1
    assert TurnStats.get(done, "p").discard_actions == 1
    assert TurnStats.get(done, "p").manual_discards == 2
  end
end
