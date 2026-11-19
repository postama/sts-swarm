defmodule Spire.HeadbuttTest do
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
    Zones
  }

  alias Spire.Content.BoardGame.Cards.Headbutt
  @fixtures __DIR__ |> Path.join("fixtures/headbutt.json") |> File.read!() |> :json.decode()

  test "32 Python scenarios agree on hits, legal discard choices and final ordered piles" do
    for c <- Headbutt.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(["idle-hand", "hidden-a", "hidden-b"] ++ example["before_discard"], &{&1, "idle"})
        |> Map.put(key, key)

      catalog = Catalog.new(Headbutt.definitions() ++ [idle], copies)

      initial =
        State.new(%{
          "p" =>
            Actor.new(:player, 10, 10,
              energy: 3,
              strength: example["strength"],
              weak: example["weak"]
            ),
          "e" => Actor.new(:enemy, 40, 40, block: 2, vulnerable: example["vulnerable"])
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key, "idle-hand"],
            draw: ["hidden-a", "hidden-b"],
            discard: example["before_discard"]
          )
        )

      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card(key, "e"))
      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])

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
        assert zones.known_top == result["selected"]

        assert {State.actor!(done, "e").hp, State.actor!(done, "e").block,
                State.actor!(done, "e").vulnerable} ==
                 {result["hp"], result["enemy_block"], result["vulnerable"]}

        assert State.actor!(done, "p").weak == result["weak"]
        assert State.actor!(done, "p").energy == result["energy"]
        assert Codec.decode_state(Codec.encode_state(done)) == done
      end
    end
  end

  test "a triggered draw sees the selected known top after cleanup, and lethal hits skip movement" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Headbutt.definitions() ++ [idle], %{
        "played" => "BGHeadbutt",
        "chosen" => "idle"
      })

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["played"], discard: ["chosen"]))
      |> Reactions.register(
        "draw-after-attack",
        Trigger.new(:attack_played, Effect.draw("p", Quantity.literal(:count, 1)))
      )

    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("played", "e"))
    assert Choices.available(waiting) == [["chosen"]]
    {queued, _} = Choices.resolve(waiting, ["chosen"])
    [id] = Reactions.available(queued)
    {drawn, trace} = Reactions.resolve(queued, id)
    assert Reactions.preview(queued, id) == %{observation: State.observe(drawn), trace: trace}
    assert State.zones!(drawn, "p").hand == ["chosen"]
    assert State.zones!(drawn, "p").discard == ["played"]
    lethal = State.put_actor(initial, "e", Actor.new(:enemy, 1, 10))
    {done, _} = CardPlay.play(lethal, catalog, "p", Action.play_card("played", "e"))
    assert done.pending_choice == nil
    assert State.zones!(done, "p").discard == ["chosen", "played"]
    assert State.zones!(done, "p").known_top == []
  end
end
