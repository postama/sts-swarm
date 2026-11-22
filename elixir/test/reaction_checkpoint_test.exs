defmodule Spire.ReactionCheckpointTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Action,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    CardMove,
    CardRef,
    ChooseCards,
    Effect,
    Power,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  def pairs_power do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    pair =
      Program.sequence([
        Effect.draw(own, one),
        ChooseCards.new(
          own,
          :hand,
          one,
          one,
          CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard)
        ),
        Program.reaction_checkpoint()
      ])

    Power.new("pairs", [
      Trigger.new(:turn_start, Program.repeat(Quantity.power(:stacks), pair), actor: own)
    ])
  end

  test "216 actual Python sequences preserve callbacks before every next draw/discard pair" do
    assert Spire.DrawDiscardPairFixture.verify(pairs_power(), "draw_discard_pairs") == 216
  end

  test "a checkpoint with no pending reactions is transparent to enclosing sequences" do
    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new())

    rule =
      Program.sequence([
        Effect.gain_energy("p", Quantity.literal(:energy, 1)),
        Program.reaction_checkpoint(),
        Effect.gain_energy("p", Quantity.literal(:energy, 2))
      ])

    {next, _} = Program.run(state, rule)
    assert State.actor!(next, "p").energy == 3
    assert next.reaction_continuations == []
  end

  test "nested checkpoints resume the inner body first after its generated reactions" do
    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new())
      |> Reactions.register(
        "a",
        Trigger.new(
          :block_gained,
          Program.sequence([
            Effect.gain_energy("p", Quantity.literal(:energy, 1)),
            Program.reaction_checkpoint(),
            Effect.lose_hp("p", Quantity.literal(:hp, 1))
          ]),
          max_per_turn: 1
        )
      )
      |> Reactions.register(
        "b",
        Trigger.new(:energy_gained, Effect.gain_block("p", Quantity.literal(:block, 2)),
          max_per_turn: 1
        )
      )

    rule =
      Program.sequence([
        Effect.gain_block("p", Quantity.literal(:block, 1)),
        Program.reaction_checkpoint(),
        Effect.gain_energy("p", Quantity.literal(:energy, 1))
      ])

    {outer, _} = Program.run(state, rule)
    [a] = Reactions.available(outer)
    {inner, _} = Reactions.resolve(outer, a)
    assert length(inner.reaction_continuations) == 2
    assert Codec.decode_state(Codec.encode_state(inner)) == inner
    [b] = Reactions.available(inner)
    {done, trace} = Reactions.resolve(inner, b)
    assert Reactions.preview_transition(inner, b) == {done, trace}

    assert {State.actor!(done, "p").hp, State.actor!(done, "p").block,
            State.actor!(done, "p").energy} == {9, 3, 2}

    assert done.reaction_continuations == []
  end

  test "resuming into a hidden draw preserves the preview chance boundary" do
    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)}, 42)
      |> State.put_zones("p", Zones.new(draw: ["secret"]))
      |> Reactions.register(
        "ability",
        Trigger.new(:block_gained, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
      )

    rule =
      Program.sequence([
        Effect.gain_block("p", Quantity.literal(:block, 1)),
        Program.reaction_checkpoint(),
        Effect.draw("p", Quantity.literal(:count, 1))
      ])

    {waiting, _} = Program.run(initial, rule)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    [id] = Reactions.available(waiting)
    preview = Reactions.preview(waiting, id)
    assert preview.status == :requires_chance
    assert preview.observation.actors["p"].energy == 1
    assert preview.observation.zones["p"].hand == []
    refute String.contains?(inspect(preview.observation), "secret")
    {done, _} = Reactions.resolve(waiting, id)
    assert State.zones!(done, "p").hand == ["secret"]
    assert waiting.rng.state == done.rng.state
    assert State.zones!(waiting, "p").hand == []
  end

  defp card_boundary(supply) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    body =
      Program.sequence([
        ChooseCards.new(
          own,
          :hand,
          one,
          one,
          CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard)
        ),
        Program.reaction_checkpoint(),
        Effect.gain_energy(own, Quantity.literal(:energy, 1))
      ])

    host =
      Card.new("host", Quantity.literal(:energy, 0), :skill, body,
        destination: :exhaust,
        exhaust_destination: if(supply, do: :supply, else: :exhaust)
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new([host, idle] ++ Spire.Content.BoardGame.Cards.Reflex.definitions(), %{
        "host" => "host",
        "reflex" => "BGReflex",
        "a" => "idle",
        "b" => "idle"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones(
        "p",
        Zones.new(hand: ["host", "reflex"], draw: ["a", "b"], known_top: ["b", "a"])
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("host"))
    {state, _} = Choices.resolve(state, ["reflex"], combat: true)
    {state, catalog}
  end

  test "parent cleanup waits across a choice and reaction boundary, including supply return" do
    for supply <- [false, true] do
      {waiting, catalog} = card_boundary(supply)
      assert State.zones!(waiting, "p").playing == ["host"]
      assert State.actor!(waiting, "p").energy == 0
      assert CardPlay.legal_actions(waiting, catalog, "p") == []
      [id] = Reactions.available(waiting)
      restored = Codec.decode_state(Codec.encode_state(waiting))
      {done, trace} = Reactions.resolve(restored, id, catalog: catalog, combat: true)

      assert Reactions.preview_transition(waiting, id, catalog: catalog, combat: true) ==
               {done, trace}

      assert State.zones!(done, "p").playing == []
      assert State.zones!(done, "p").hand == ["b", "a"]
      assert State.zones!(done, "p").exhaust == if(supply, do: [], else: ["host"])
      assert State.zones!(done, "p").supply == if(supply, do: ["host"], else: [])
      assert State.actor!(done, "p").energy == 1
      assert done.reaction_continuations == []
    end
  end

  test "immediate defeat skips remaining text but completes the waiting parent" do
    {waiting, catalog} = card_boundary(true)

    waiting =
      Reactions.register(
        waiting,
        "lethal",
        Trigger.new(:block_gained, Effect.lose_hp("p", Quantity.literal(:hp, 10)))
      )

    {waiting, _} = Program.run(waiting, Effect.gain_block("p", Quantity.literal(:block, 1)))
    lethal = Enum.find(waiting.reactions.pending, &(&1.trigger == "lethal"))
    # Resolve Reflex first; its frame cannot resume until the other event is handled.
    [reflex | _] = Reactions.available(waiting)
    {ready, _} = Reactions.resolve(waiting, reflex, catalog: catalog, combat: true)
    assert State.zones!(ready, "p").playing == ["host"]
    {done, _} = Reactions.resolve(ready, lethal.id, catalog: catalog, combat: true)
    assert State.outcome(done) == :lost
    assert State.actor!(done, "p").energy == 0
    assert State.zones!(done, "p").supply == ["host"]
    assert State.zones!(done, "p").playing == []
    assert done.reaction_continuations == []
  end
end
