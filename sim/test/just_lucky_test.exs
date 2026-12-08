defmodule Spire.JustLuckyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Die,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.JustLucky
  @fixtures __DIR__ |> Path.join("fixtures/just_lucky.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
  defp die(0), do: %Die{}
  defp die(face), do: %Die{initial: face, face: face, locked: true}

  defp snapshot(state, expected) do
    zones = State.zones!(state, "p")

    assert {zones.hand, zones.draw, zones.discard} ==
             {expected["hand"], expected["draw"], expected["discard"]}

    assert zones.playing == []
    player = State.actor!(state, "p")
    enemy = State.actor!(state, "e")

    assert {player.block, player.energy, player.weak} ==
             {expected["block"], expected["energy"], expected["weak"]}

    assert {enemy.hp, enemy.block, enemy.vulnerable} ==
             {expected["hp"], expected["enemy_block"], expected["vulnerable"]}

    assert state.rng.state == expected["rng_state"]
    assert TurnStats.get(state, "p").attacks_played == 1
    assert TurnStats.get(state, "p").cards_drawn == 0
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "360 Python cases compare every die face, absent roll, Scry subset, capped Block and hit modifiers" do
    assert length(@fixtures["cases"]) == 360

    for example <- @fixtures["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          JustLucky.definitions() ++ [idle()],
          Map.new(example["draw"] ++ ["held", "old"], &{&1, "idle"}) |> Map.put(key, key)
        )

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                block: example["block"],
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["enemy_block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(hand: [key, "held"], draw: example["draw"], discard: ["old"])
        )
        |> State.put_stance("p", String.to_existing_atom(example["stance"]))

      initial = %{initial | die: die(example["face"])}
      action = Action.play_card(key, "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {waiting, trace} = CardPlay.play(initial, catalog, "p", action)
      preview = CardPlay.preview(initial, catalog, "p", action)
      assert waiting.die == initial.die
      assert State.actor!(waiting, "e").hp == example["waiting"]["hp"]
      assert State.actor!(waiting, "p").block == example["waiting"]["block"]

      if waiting.pending_choice do
        assert example["face"] in 1..3
        assert Choices.available(waiting) == Enum.map(example["results"], & &1["selected"])
        assert preview.status == :requires_chance
        assert preview.observation.actors["e"].hp == example["waiting"]["hp"]
        assert preview.observation.pending_choice == nil

        for result <- example["results"] do
          {done, trace} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), result["selected"],
              combat: true
            )

          assert Choices.preview(waiting, result["selected"], combat: true) == %{
                   observation: State.observe(done),
                   trace: trace
                 }

          snapshot(done, result["after"])
          assert done.die == initial.die
        end
      else
        assert example["results"] == []
        assert preview == %{observation: State.observe(waiting), trace: trace}
        snapshot(waiting, example["waiting"])
      end
    end

    for card <- JustLucky.definitions() do
      assert Cards.fetch!(card.key) == card
      assert card.character == :watcher
      assert card.rarity == :common
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "modified current face controls the branch while Energy and die stay unchanged" do
    for card <- JustLucky.definitions(), {original, current} <- [{4, 3}, {3, 4}] do
      catalog =
        Catalog.new(JustLucky.definitions() ++ [idle()], %{
          "lucky" => card.key,
          "a" => "idle",
          "b" => "idle"
        })

      initial =
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 6), "e" => Actor.new(:enemy, 40, 40)},
          42
        )
        |> State.put_zones(
          "p",
          Zones.new(hand: ["lucky"], draw: ["a", "b"], known_top: ["b", "a"])
        )

      initial = %{initial | die: %Die{initial: original, face: current, locked: true}}
      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("lucky", "e"))

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("lucky", "e")).observation ==
               State.observe(done)

      assert State.actor!(done, "p").energy == 6
      assert done.die == initial.die

      if current == 3 do
        assert done.pending_choice.maximum == if(card.key == "BGJustLucky", do: 1, else: 2)
        assert State.actor!(done, "p").block == 0
      else
        assert done.pending_choice == nil
        assert State.actor!(done, "p").block == 1
        refute Enum.any?(trace, &(&1.op == :scry))
      end
    end
  end

  test "victory skips both die branches, correcting Python's post-victory Block" do
    for example <- @fixtures["terminal_examples"] do
      catalog =
        Catalog.new(JustLucky.definitions() ++ [idle()], %{
          "lucky" => example["key"],
          "hidden" => "idle"
        })

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 1, 10)}, 42)
        |> State.put_zones("p", Zones.new(hand: ["lucky"], draw: ["hidden"]))

      initial = %{initial | die: die(example["face"])}
      {won, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("lucky", "e"))

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("lucky", "e")) == %{
               observation: State.observe(won),
               trace: trace
             }

      assert State.outcome(won) == :won
      assert State.actor!(won, "p").block == 0
      assert State.zones!(won, "p").draw == ["hidden"]
      assert State.zones!(won, "p").known_top == []
      assert State.zones!(won, "p").discard == ["lucky"]
      assert won.pending_choice == nil
      assert won.rng == initial.rng
      if example["face"] == 4, do: assert(example["python"]["block"] == 1)
      refute Enum.any?(trace, &(&1.op in [:scry, :gain_block]))
    end
  end
end
