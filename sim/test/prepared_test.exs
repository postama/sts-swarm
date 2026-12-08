defmodule Spire.PreparedTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Prepared
  @fixtures __DIR__ |> Path.join("fixtures/prepared.json") |> File.read!() |> :json.decode()

  test "72 Python scenarios verify post-draw subsets, short hands, memory, RNG and corrected cleanup order" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(
          example["before_hand"] ++ example["before_draw"] ++ example["before_discard"],
          &{&1, "idle"}
        )
        |> Map.put(key, key)

      catalog = Catalog.new(Prepared.definitions() ++ [idle], copies)

      initial =
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)},
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key | example["before_hand"]],
            draw: example["before_draw"],
            discard: example["before_discard"],
            draw_blocked: example["blocked"],
            retained: example["before_hand"]
          )
        )

      action = Action.play_card(key)
      {waiting, _} = CardPlay.play(initial, catalog, "p", action)

      if not example["blocked"],
        do: assert(CardPlay.preview(initial, catalog, "p", action).status == :requires_chance)

      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])
      assert Codec.decode_state(Codec.encode_state(waiting)) == waiting

      for result <- example["results"] do
        done =
          if waiting.pending_choice do
            {done, trace} = Choices.resolve(waiting, result["selected"])

            assert Choices.preview(waiting, result["selected"]) == %{
                     observation: State.observe(done),
                     trace: trace
                   }

            done
          else
            waiting
          end

        zones = State.zones!(done, "p")
        assert zones.hand == result["hand"]
        assert zones.draw == result["draw"]
        assert zones.discard == result["discard"]
        assert Enum.sort(zones.discard) == Enum.sort(result["python_discard"])
        assert zones.retained == result["retained"]
        assert State.actor!(done, "p").energy == result["energy"]
        assert done.rng.state == result["rng_state"]
        assert TurnStats.get(done, "p").manual_discards == result["manual_discards"]

        assert TurnStats.get(done, "p").discard_actions ==
                 if(result["selected"] == [], do: 0, else: 1)
      end
    end

    for c <- Prepared.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "Prepared+ moves both Reflex and Tactician before their shared-window abilities resolve" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "prepared" => "BGPrepared+",
        "reflex" => "BGReflex",
        "tactician" => "BGTactician",
        "a" => "idle",
        "b" => "idle"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(hand: ["prepared", "reflex", "tactician"], draw: ["a", "b"])
      )
      |> Reactions.register(
        "per-action",
        Trigger.new(:discard_action, Effect.gain_block("p", Quantity.literal(:block, 1)))
      )

    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("prepared"))
    {queued, _} = Choices.resolve(waiting, ["reflex", "tactician"])
    assert State.zones!(queued, "p").discard == ["reflex", "tactician", "prepared"]
    assert TurnStats.get(queued, "p").manual_discards == 2
    assert TurnStats.get(queued, "p").discard_actions == 1
    assert length(Reactions.available(queued)) == 3
    tac = Enum.find(queued.reactions.pending, &(&1.body.op == :sequence))
    draw = Enum.find(queued.reactions.pending, &(&1.body.op == :draw))
    block = Enum.find(queued.reactions.pending, &(&1.body.op == :gain_block))
    {exhausted, _} = Reactions.resolve(queued, tac.id)
    assert State.zones!(exhausted, "p").exhaust == ["tactician"]
    {drawn, _} = Reactions.resolve(exhausted, draw.id)
    assert Enum.sort(State.zones!(drawn, "p").hand) == ["a", "b", "prepared", "reflex"]
    {done, _} = Reactions.resolve(drawn, block.id)
    assert State.actor!(done, "p").energy == 3
    assert State.actor!(done, "p").block == 1
  end
end
