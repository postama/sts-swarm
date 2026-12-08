defmodule Spire.ChoosePlayerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    ChoosePlayer,
    Choices,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  defp initial do
    State.new(
      %{
        "p" => Actor.new(:player, 10, 10, energy: 3, block: 19),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      },
      42
    )
    |> State.put_zones("p", Zones.new())
    |> State.put_zones("q", Zones.new())
  end

  test "any living player including self is eligible, and continuation stays with the chooser" do
    recipient = Target.relative(:chosen_player)

    rule =
      Program.sequence([
        ChoosePlayer.new("p", Effect.gain_block(recipient, Quantity.literal(:block, 3))),
        Effect.gain_energy("p", Quantity.literal(:energy, 1))
      ])

    state =
      State.new(Map.put(initial().actors, "defeated", Actor.new(:player, 0, 10)), 42)
      |> State.put_zones("p", Zones.new())
      |> State.put_zones("q", Zones.new())

    {waiting, _} = Program.run(state, rule)
    assert Choices.available(waiting) == ["p", "q"]
    assert Choices.action_tag(waiting) == :choose_player
    assert State.actor!(waiting, "p").energy == 3

    for target <- Choices.available(waiting) do
      {done, trace} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target)
      assert State.actor!(done, target).block == if(target == "p", do: 20, else: 3)
      assert State.actor!(done, "p").energy == 4
      assert State.actor!(done, "e").block == 0
      assert done.rng == state.rng
      assert Choices.preview(waiting, target) == %{observation: State.observe(done), trace: trace}
    end

    assert_raise ArgumentError, fn -> Choices.resolve(waiting, "e") end
    assert_raise ArgumentError, fn -> Choices.resolve(waiting, "defeated") end
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
  end

  test "nested player choices preserve their own recipient binding and actor context" do
    chosen = Target.relative(:chosen_player)
    own = Target.relative(:self)
    nested = ChoosePlayer.new(own, Effect.gain_block(chosen, Quantity.literal(:block, 2)))
    body = Program.sequence([nested, Effect.gain_block(chosen, Quantity.literal(:block, 1))])
    rule = ChoosePlayer.new(own, body) |> Program.bind_targets(%{self: "p"})
    state = initial() |> State.put_actor("p", Actor.new(:player, 10, 10))
    {outer, _} = Program.run(state, rule)
    {inner, _} = Choices.resolve(outer, "p")
    assert Choices.available(inner) == ["p", "q"]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(inner)), "q")
    assert State.actor!(done, "q").block == 2
    assert State.actor!(done, "p").block == 1
  end

  test "a card pays once and waits for a serializable player choice before cleanup" do
    body =
      ChoosePlayer.new(
        Target.relative(:self),
        Effect.gain_block(Target.relative(:chosen_player), Quantity.literal(:block, 3))
      )

    card = Card.new("probe", Quantity.literal(:energy, 1), :skill, body)
    catalog = Catalog.new([card], %{"physical" => card.key})

    state =
      State.new(Map.delete(initial().actors, "q"), 42)
      |> State.put_zones("p", Zones.new(hand: ["physical"]))

    state = %{state | die: %Spire.Die{initial: 3, face: 3, locked: true}}

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {waiting, _} = Combat.step(combat, {:play, Action.play_card("physical")})
    assert Combat.legal_actions(waiting) == [{:choose_player, "p"}]
    assert State.zones!(waiting.state, "p").playing == ["physical"]
    assert State.actor!(waiting.state, "p").energy == 2
    action = {:choose_player, "p"}
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    {done, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), action)
    assert State.actor!(done.state, "p").block == 20
    assert State.zones!(done.state, "p").discard == ["physical"]
    assert Spire.TurnStats.get(done.state, "p").cards_played == 1
    assert Combat.preview(waiting, action).trace == trace
    assert Codec.decode_combat(Codec.encode_combat(done)) == done
    assert CardPlay.legal_actions(done.state, catalog, "p") == []

    bad =
      :json.decode(Codec.encode_state(waiting.state))
      |> put_in(["payload", "pending_choice", "candidates"], ["e"])

    assert_raise ArgumentError, fn ->
      Codec.decode_state(:json.encode(bad) |> IO.iodata_to_binary())
    end
  end

  test "an explicit sole-player policy resolves directly without losing bindings or continuation" do
    target = Target.relative(:chosen_player)

    choice =
      ChoosePlayer.new("p", Effect.gain_block(target, Quantity.literal(:block, 3)),
        auto_single: true
      )

    rule = Program.sequence([choice, Effect.gain_energy("p", Quantity.literal(:energy, 1))])
    state = State.new(Map.delete(initial().actors, "q")) |> State.put_zones("p", Zones.new())
    {done, trace} = Program.run(state, rule)
    assert done.pending_choice == nil
    assert State.actor!(done, "p").block == 20
    assert State.actor!(done, "p").energy == 4
    assert Enum.any?(trace, &match?(%{op: :player_chosen, target: "p", automatic: true}, &1))
    assert Program.preview(state, rule) == %{observation: State.observe(done), trace: trace}
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    {waiting, _} = Program.run(initial(), rule)
    assert Choices.available(waiting) == ["p", "q"]
    assert waiting.pending_choice.spec.auto_single
    {selected, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "q")
    assert State.actor!(selected, "q").block == 3
    assert State.actor!(selected, "p").energy == 4
    assert_raise ArgumentError, fn -> ChoosePlayer.new("p", choice.body, auto_single: 1) end
  end
end
