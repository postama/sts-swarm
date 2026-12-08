defmodule Spire.CardPlayTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/card_play.json") |> File.read!() |> :json.decode()

  defp setup_case(example) do
    kinds = %{"attack" => :attack, "skill" => :skill, "power" => :power}

    destinations = %{
      "discard" => :discard,
      "exhaust" => :exhaust,
      "powers" => :powers,
      "draw" => :draw
    }

    effects =
      Enum.map(example["effects"], fn [op, value, side] ->
        actor = Target.relative(if(side == "self", do: :self, else: :target))

        case op do
          "damage" -> Effect.damage(actor, Quantity.literal(:damage, value))
          "draw" -> Effect.draw(actor, Quantity.literal(:count, value))
          "gain_block" -> Effect.gain_block(actor, Quantity.literal(:block, value))
          "lose_hp" -> Effect.lose_hp(actor, Quantity.literal(:hp, value))
          "heal" -> Effect.heal(actor, Quantity.literal(:hp, value))
        end
      end)

    card =
      Card.new(
        "play",
        Quantity.literal(:energy, example["cost"]),
        kinds[example["kind"]],
        Program.sequence(effects),
        target: if(example["target"] == "enemy", do: :enemy, else: :none),
        destination: destinations[example["destination"]]
      )

    others =
      for key <- ["idle", "a", "b", "c"],
          do: Card.new(key, Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    locked =
      Card.new("locked", Quantity.literal(:energy, 0), :status, Program.sequence([]),
        playable: false
      )

    catalog =
      Catalog.new(
        [card, locked | others],
        Map.new(["play", "locked", "idle", "a", "b", "c"], &{&1, &1})
      )

    state =
      State.new(
        %{
          "player" => Actor.new(:player, 2, 10, energy: example["energy"]),
          "enemy" => Actor.new(:enemy, 5, 5)
        },
        example["seed"]
      )
      |> State.put_zones(
        "player",
        Zones.new(hand: ["play", "idle", "locked"], draw: ["a"], discard: ["b", "c"])
      )

    {state, catalog, card}
  end

  test "base legal actions, resources, card zones and RNG agree with Python card plays" do
    for example <- @fixtures["cases"] do
      {state, catalog, card} = setup_case(example)

      assert Enum.map(CardPlay.legal_actions(state, catalog, "player"), & &1.copy) ==
               example["legal"]

      target = if card.target == :enemy, do: "enemy", else: nil
      action = Action.play_card("play", target)
      assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog
      assert Codec.decode_action(Codec.encode_action(action)) == action

      next =
        if example["played"] do
          {next, trace} = CardPlay.play(state, catalog, "player", action)
          preview = CardPlay.preview(state, catalog, "player", action)

          if Map.get(preview, :status) != :requires_chance,
            do: assert(preview == %{observation: State.observe(next), trace: trace})

          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "player", action) end
          state
        end

      expected = Map.merge(example["after"], example["correction"])
      player = State.actor!(next, "player")
      enemy = State.actor!(next, "enemy")
      zones = State.zones!(next, "player")

      assert {player.hp, player.block, player.energy} ==
               {expected["player_hp"], expected["block"], expected["energy"]}

      assert {enemy.hp, enemy.block} == {expected["enemy_hp"], expected["enemy_block"]}

      for field <- [:hand, :draw, :discard, :exhaust, :powers],
          do: assert(Map.fetch!(zones, field) == expected[Atom.to_string(field)])

      assert zones.playing == []
      assert next.rng.state == expected["rng_state"]

      winner =
        case State.outcome(next) do
          :won -> "player"
          :lost -> "enemy"
          :ongoing -> :null
        end

      assert winner == expected["winner"]
      assert State.zones!(state, "player").hand == ["play", "idle", "locked"]
    end
  end

  test "unknown draws stop previews while the playing card is still set aside" do
    example = Enum.find(@fixtures["cases"], &(&1["name"] == "draw" and &1["energy"] == 1))
    {state, catalog, _card} = setup_case(example)
    action = Action.play_card("play")

    other =
      State.put_zones(
        state,
        "player",
        Zones.new(hand: ["play", "idle", "locked"], draw: ["b"], discard: ["c", "a"])
      )

    # Keep public discard identical when comparing hidden-order alternatives.
    a =
      State.put_zones(
        state,
        "player",
        Zones.new(hand: ["play", "idle", "locked"], draw: ["a", "b"], discard: ["c"])
      )

    b =
      State.put_zones(
        other,
        "player",
        Zones.new(hand: ["play", "idle", "locked"], draw: ["b", "a"], discard: ["c"])
      )

    preview = CardPlay.preview(a, catalog, "player", action)
    assert preview == CardPlay.preview(b, catalog, "player", action)
    assert preview.status == :requires_chance
    assert preview.observation.zones["player"].playing == ["play"]
    assert preview.observation.actors["player"].energy == 0
  end

  test "card-play reactions run after printed effects and cleanup, and block another card play" do
    example = Enum.find(@fixtures["cases"], &(&1["name"] == "rebound" and &1["energy"] == 3))
    {state, catalog, _} = setup_case(example)
    trigger = Trigger.new(:skill_played, Effect.draw("player", Quantity.literal(:count, 1)))
    state = Reactions.register(state, "draw-after-skill", trigger)
    {next, _} = CardPlay.play(state, catalog, "player", Action.play_card("play"))
    assert List.last(State.zones!(next, "player").draw) == "play"
    assert CardPlay.legal_actions(next, catalog, "player") == []
    [id] = Reactions.available(next)
    {resolved, _} = Reactions.resolve(next, id)
    assert List.last(State.zones!(resolved, "player").hand) == "play"
    assert State.zones!(resolved, "player").playing == []
  end

  test "legal enemy targets exclude dead actors and duplicate card copies retain distinct identity" do
    example = Enum.find(@fixtures["cases"], &(&1["name"] == "damage" and &1["energy"] == 3))
    {state, _catalog, card} = setup_case(example)
    catalog = Catalog.new([card], %{"copy1" => "play", "copy2" => "play"})
    state = State.put_zones(state, "player", Zones.new(hand: ["copy1", "copy2"]))

    state = %{
      state
      | actors: Map.put(state.actors, "dead", Actor.new(:enemy, 0, 5)),
        enemy_layout: %{state.enemy_layout | rows: Map.put(state.enemy_layout.rows, "dead", 0)}
    }

    actions = CardPlay.legal_actions(state, catalog, "player")
    assert actions == [Action.play_card("copy1", "enemy"), Action.play_card("copy2", "enemy")]

    assert_raise ArgumentError, fn ->
      CardPlay.play(state, catalog, "player", Action.play_card("copy1", "dead"))
    end

    {next, _} = CardPlay.play(state, catalog, "player", hd(actions))
    assert State.zones!(next, "player").hand == ["copy2"]
    assert State.zones!(next, "player").discard == ["copy1"]
    renamed = %{card | key: "unseen-name"}
    assert Card.mechanics(renamed) == Card.mechanics(card)
    assert Codec.decode_card(Codec.encode_card(renamed)) == renamed
  end
end
