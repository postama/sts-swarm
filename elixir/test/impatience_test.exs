defmodule Spire.ImpatienceTest do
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
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Impatience
  @fixtures __DIR__ |> Path.join("fixtures/impatience.json") |> File.read!() |> :json.decode()
  defp idle(key, kind),
    do: Card.new(key, Quantity.literal(:energy, 0), kind, Program.sequence([]))

  defp initial(seed),
    do:
      State.new(
        %{
          "p" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 40, 40)
        },
        seed
      )

  test "256 Python plays compare conditional draw, legality, hidden previews, piles and RNG" do
    assert length(@fixtures["cases"]) == 256

    for example <- @fixtures["cases"] do
      held =
        Enum.map(example["held"], fn entry ->
          idle(
            entry["copy"],
            Enum.find(Spire.CardFilter.kinds(), &(Atom.to_string(&1) == entry["kind"]))
          )
        end)

      other =
        Enum.map(example["draw"] ++ example["discard"], fn copy ->
          idle(copy, if(copy == "discard-attack", do: :attack, else: :skill))
        end)

      copies =
        Map.new(held ++ other, &{&1.key, &1.key}) |> Map.put(example["key"], example["key"])

      catalog = Catalog.new(Impatience.definitions() ++ held ++ other, copies)
      held_copies = Enum.map(held, & &1.key)

      state =
        initial(example["seed"])
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [example["key"] | held_copies],
            draw: example["draw"],
            discard: example["discard"],
            draw_blocked: example["blocked"]
          )
        )

      action = Action.play_card(example["key"])
      assert action in CardPlay.legal_actions(state, catalog, "p")
      {done, trace} = CardPlay.play(state, catalog, "p", action)
      zones = State.zones!(done, "p")
      assert zones.hand == example["after"]["hand"]
      assert zones.draw == example["after"]["draw"]
      assert zones.discard == example["after"]["discard"]
      assert zones.exhaust == []
      assert zones.playing == []
      assert done.rng.state == example["after"]["rng_state"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
      preview = CardPlay.preview(state, catalog, "p", action)

      drawing =
        not example["blocked"] and Enum.all?(held, &(&1.kind != :attack)) and
          example["draw"] ++ example["discard"] != []

      if drawing do
        assert preview.status == :requires_chance
        assert preview.observation.zones["p"].hand == held_copies
        assert preview.observation.zones["p"].playing == [example["key"]]
      else
        assert preview == %{observation: State.observe(done), trace: trace}
      end
    end

    for card <- Impatience.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "discarding the last Attack with Survivor enables the full draw even if the first draw is an Attack" do
    for card <- Impatience.definitions() do
      attack = idle("attack", :attack)
      skill = idle("skill", :skill)

      catalog =
        Catalog.new(Cards.definitions() ++ [attack, skill], %{
          "copy" => card.key,
          "survivor" => "BGSurvivor",
          "held" => "attack",
          "top" => "attack",
          "middle" => "skill",
          "bottom" => "skill"
        })

      state =
        initial(42)
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["copy", "survivor", "held"],
            draw: ["bottom", "middle", "top"],
            known_top: ["top", "middle", "bottom"]
          )
        )
        |> State.put_actor("p", Actor.new(:player, 10, 10, energy: 1))

      {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("survivor"))
      {ready, _} = Choices.resolve(waiting, ["held"])
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("copy"))

      expected =
        if card.key == "BGImpatience", do: ["top", "middle"], else: ["top", "middle", "bottom"]

      assert State.zones!(done, "p").hand == expected
      assert State.zones!(done, "p").discard == ["held", "survivor", "copy"]
      assert State.actor!(done, "p").energy == 0

      assert CardPlay.preview(ready, catalog, "p", Action.play_card("copy")) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end
end
