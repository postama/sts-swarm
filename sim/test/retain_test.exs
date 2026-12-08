defmodule Spire.RetainTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Condition,
    Die,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/retain.json") |> File.read!() |> :json.decode()

  defp build(seed) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    amount =
      Quantity.add(
        Quantity.literal(:damage, 1),
        Quantity.as(:damage, Quantity.scale(Quantity.played_card(:retained_last_turn), 2))
      )

    keep =
      Card.new(
        "keep",
        Quantity.literal(:energy, 1),
        :attack,
        Program.hits(own, [target], [amount]),
        target: :enemy,
        retain: true
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    copies = %{
      "keep-a" => "keep",
      "keep-b" => "keep",
      "i1" => "idle",
      "i2" => "idle",
      "i3" => "idle",
      "i4" => "idle"
    }

    catalog = Catalog.new([keep, idle], copies)

    state =
      State.new(
        %{
          "player" => Actor.new(:player, 30, 30, energy: 3),
          "enemy" => Actor.new(:enemy, 100, 100)
        },
        seed
      )
      |> State.put_zones(
        "player",
        Zones.new(hand: ["keep-a", "keep-b"], draw: ["i1", "i2", "i3", "i4"])
      )

    state = %{state | die: %Die{initial: 3, face: 3, locked: true}}

    Combat.new(state, catalog, "player", ["enemy"], %{"enemy" => Program.sequence([])},
      phase: :play,
      turn: 1,
      hand_size: 2
    )
  end

  defp finish_discards(combat) do
    case Combat.legal_actions(combat) do
      [{:discard, _} = action | _] ->
        {next, _} = Combat.step(combat, action)
        finish_discards(next)

      _ ->
        combat
    end
  end

  defp assert_snapshot(combat, expected) do
    zones = State.zones!(combat.state, "player")
    assert zones.hand == expected["hand"]
    assert zones.draw == expected["draw"]
    assert zones.discard == expected["discard"]
    assert zones.retained == expected["retained"]
    assert State.actor!(combat.state, "enemy").hp == expected["enemy_hp"]
    assert State.actor!(combat.state, "player").energy == expected["energy"]
    assert combat.turn == expected["turn"]
    assert combat.state.die.face == expected["face"]
    assert combat.state.rng.state == expected["rng_state"]
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end

  test "retention, per-copy bonus snapshots and redraw memory agree with Python" do
    for example <- @fixtures["cases"] do
      combat = build(example["seed"])
      assert_snapshot(combat, example["initial"])

      Enum.reduce(example["steps"], combat, fn step, combat ->
        action =
          if step["choice"] == "end",
            do: :end_turn,
            else: {:play, Action.play_card(step["choice"], "enemy")}

        {next, _} = Combat.step(combat, action)
        next = finish_discards(next)
        assert_snapshot(next, step["after"])
        next
      end)
    end
  end

  test "retained cards stay out of discard choices and draw adds the full normal count" do
    {next, _} = Combat.step(build(0), :end_turn)
    zones = State.zones!(next.state, "player")
    assert length(zones.hand) == 4
    assert zones.retained == ["keep-a", "keep-b"]
    {ending, _} = Combat.step(next, :end_turn)

    assert Enum.all?(Combat.legal_actions(ending), fn {:discard, copy} ->
             copy not in zones.retained
           end)
  end

  test "leaving hand clears memory even if a triggered draw returns the same copy immediately" do
    condition =
      Condition.compare(
        :eq,
        Quantity.played_card(:retained_last_turn),
        Quantity.literal(:count, 1)
      )

    body =
      Program.conditional(
        condition,
        Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 2))
      )

    card =
      Card.new("return", Quantity.literal(:energy, 0), :skill, body,
        retain: true,
        destination: :draw
      )

    catalog = Catalog.new([card], %{"a" => "return"})

    state =
      State.new(%{"player" => Actor.new(:player, 5, 10), "enemy" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("player", Zones.new(hand: ["a"], retained: ["a"]))
      |> Reactions.register(
        "draw",
        Trigger.new(:skill_played, Effect.draw("player", Quantity.literal(:count, 1)))
      )

    {played, _} = CardPlay.play(state, catalog, "player", Action.play_card("a"))
    assert State.actor!(played, "player").energy == 2
    assert State.zones!(played, "player").retained == []
    [id] = Reactions.available(played)
    {drawn, _} = Reactions.resolve(played, id)
    assert State.zones!(drawn, "player").hand == ["a"]
    assert State.zones!(drawn, "player").retained == []
    {fresh_play, _} = CardPlay.play(drawn, catalog, "player", Action.play_card("a"))
    assert State.actor!(fresh_play, "player").energy == 2
    assert Codec.decode_card(Codec.encode_card(card)) == card
  end

  test "play-context costs distinguish identical copies and remain numeric model inputs" do
    cost = Quantity.as(:energy, Quantity.scale(Quantity.played_card(:retained_last_turn), 2))
    card = Card.new("conditional-cost", cost, :skill, Program.sequence([]))
    catalog = Catalog.new([card], %{"old" => card.key, "fresh" => card.key})

    state =
      State.new(%{
        "player" => Actor.new(:player, 5, 10, energy: 1),
        "enemy" => Actor.new(:enemy, 10, 10)
      })
      |> State.put_zones("player", Zones.new(hand: ["old", "fresh"], retained: ["old"]))

    assert CardPlay.legal_actions(state, catalog, "player") == [Action.play_card("fresh")]
    assert Card.mechanics(card).cost.input.input.resource == :retained_last_turn
    assert_raise ArgumentError, fn -> Zones.new(hand: ["a"], retained: ["missing"]) end
  end
end
