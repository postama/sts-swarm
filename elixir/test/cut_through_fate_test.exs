defmodule Spire.CutThroughFateTest do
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
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.CutThroughFate

  @fixtures __DIR__
            |> Path.join("fixtures/cut_through_fate.json")
            |> File.read!()
            |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp state(zones, hp \\ 100),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, hp, 100)},
        42
      )
      |> State.put_zones("p", zones)

  test "160 actual Python scenarios compare hit modifiers, Scry choices and subsequent draw or reshuffle" do
    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          CutThroughFate.definitions() ++ [idle()],
          Map.new(example["draw"] ++ ["held", "old"], &{&1, "idle"}) |> Map.put(key, key)
        )

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: example["energy"],
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key, "held"],
            draw: example["draw"],
            discard: ["old"],
            draw_blocked: example["blocked"]
          )
        )
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))

      action = Action.play_card(key, "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      if example["played"] do
        {waiting, _} = CardPlay.play(initial, catalog, "p", action)
        assert State.actor!(waiting, "e").hp == example["waiting"]["hp"]
        assert State.actor!(waiting, "e").block == example["waiting"]["block"]

        if waiting.pending_choice do
          assert Choices.available(waiting) == Enum.map(example["results"], & &1["selected"])
          assert waiting.pending_choice.candidates == example["waiting"]["revealed"]
          assert State.zones!(waiting, "p").hand == ["held"]
          assert State.zones!(waiting, "p").playing == [key]
          preview = CardPlay.preview(initial, catalog, "p", action)
          assert preview.status == :requires_chance
          assert preview.observation.actors["e"].hp == example["waiting"]["hp"]
          assert preview.observation.pending_choice == nil
        end

        for result <- example["results"] do
          done =
            if waiting.pending_choice do
              {done, _} =
                Choices.resolve(
                  Codec.decode_state(Codec.encode_state(waiting)),
                  result["selected"],
                  combat: true
                )

              done
            else
              waiting
            end

          expected = result["after"]
          zones = State.zones!(done, "p")
          assert zones.hand == expected["hand"]
          assert zones.draw == expected["draw"]
          assert zones.discard == expected["discard"]
          assert zones.playing == []
          enemy = State.actor!(done, "e")

          assert {enemy.hp, enemy.block, enemy.vulnerable} ==
                   {expected["hp"], expected["block"], expected["vulnerable"]}

          assert State.actor!(done, "p").energy == expected["energy"]
          assert State.actor!(done, "p").weak == expected["weak"]
          assert done.rng.state == expected["rng_state"]
          assert TurnStats.get(done, "p").attacks_played == 1
          assert TurnStats.get(done, "p").cards_drawn == if(example["blocked"], do: 0, else: 1)
          assert Codec.decode_state(Codec.encode_state(done)) == done
        end
      end
    end

    for card <- CutThroughFate.definitions() do
      assert Cards.fetch!(card.key) == card
      assert card.character == :watcher
      assert card.rarity == :common
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "Scry determines the subsequent draw: keeping a known card previews exactly, discarding the window renews uncertainty" do
    catalog =
      Catalog.new(
        CutThroughFate.definitions() ++ [idle()],
        %{"cut" => "BGCutThroughFate", "hidden" => "idle", "a" => "idle", "b" => "idle"}
      )

    initial = state(Zones.new(hand: ["cut"], draw: ["hidden", "a", "b"]))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("cut", "e"))
    assert State.actor!(waiting, "e").hp == 99
    assert State.zones!(waiting, "p").known_top == ["b", "a"]
    {kept, trace} = Choices.resolve(waiting, ["b"], combat: true)

    assert Choices.preview(waiting, ["b"], combat: true) == %{
             observation: State.observe(kept),
             trace: trace
           }

    assert State.zones!(kept, "p").hand == ["a"]
    assert State.zones!(kept, "p").discard == ["b", "cut"]
    preview = Choices.preview(waiting, ["b", "a"], combat: true)
    assert preview.status == :requires_chance
    assert preview.observation.zones["p"].discard == ["b", "a"]
    assert preview.observation.zones["p"].playing == ["cut"]
    assert preview.observation.zones["p"].hand == []
    {all, _} = Choices.resolve(waiting, ["b", "a"], combat: true)
    assert State.zones!(all, "p").hand == ["hidden"]
    assert State.zones!(all, "p").discard == ["b", "a", "cut"]
  end

  test "a follow-up reshuffle excludes the currently resolving card" do
    catalog =
      Catalog.new(CutThroughFate.definitions() ++ [idle()], %{
        "cut" => "BGCutThroughFate",
        "a" => "idle"
      })

    {waiting, _} =
      CardPlay.play(
        state(Zones.new(hand: ["cut"], draw: ["a"])),
        catalog,
        "p",
        Action.play_card("cut", "e")
      )

    preview = Choices.preview(waiting, ["a"], combat: true)
    assert preview.status == :requires_chance
    {done, _} = Choices.resolve(waiting, ["a"], combat: true)
    assert State.zones!(done, "p").hand == ["a"]
    assert State.zones!(done, "p").discard == ["cut"]
    assert State.zones!(done, "p").draw == []
  end

  test "lethal victory skips Scry and draw, leaves hidden order untouched, and completes cleanup" do
    for example <- @fixtures["terminal_examples"] do
      catalog =
        Catalog.new(CutThroughFate.definitions() ++ [idle()], %{
          "cut" => example["key"],
          "hidden" => "idle"
        })

      initial = state(Zones.new(hand: ["cut"], draw: ["hidden"]), 1)
      preview = CardPlay.preview(initial, catalog, "p", Action.play_card("cut", "e"))
      {won, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("cut", "e"))
      assert preview == %{observation: State.observe(won), trace: trace}
      assert State.outcome(won) == :won
      assert won.pending_choice == nil
      assert State.zones!(won, "p").draw == ["hidden"]
      assert State.zones!(won, "p").known_top == []
      assert State.zones!(won, "p").discard == ["cut"]
      assert won.rng == initial.rng
      assert example["python"]["hand"] == ["hidden"]
      assert example["python"]["draw"] == []
      refute Enum.any?(trace, &(&1.op in [:scry, :draw]))
    end
  end
end
