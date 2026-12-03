defmodule Spire.EtherealTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardAbilities,
    CardMove,
    CardRef,
    Catalog,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/ethereal.json") |> File.read!() |> :json.decode()

  test "sixteen end-turn boundaries cover ordinary Exhaust and returns to supply" do
    own = Target.relative(:self)

    supply_fixtures =
      __DIR__ |> Path.join("fixtures/ethereal_supply.json") |> File.read!() |> :json.decode()

    for example <- @fixtures["cases"] ++ supply_fixtures["cases"] do
      hooks =
        if example["draw"],
          do: [
            Trigger.new(:card_exhausted, Effect.draw(own, Quantity.literal(:count, 1)))
          ],
          else: []

      combat =
        build(
          [
            card("ethereal",
              ethereal: true,
              retain: example["retain"],
              intrinsic: hooks,
              exhaust_destination: if(example["return_to_supply"], do: :supply, else: :exhaust)
            ),
            card("normal"),
            card("retained", retain: true),
            card("new",
              ethereal: example["new_ethereal"],
              intrinsic: [
                Trigger.new(:card_turn_end, Effect.lose_hp(own, Quantity.literal(:hp, 4)))
              ]
            )
          ],
          Zones.new(hand: ["ethereal", "normal", "retained"], draw: ["new"])
        )

      {queued, _} = Combat.step(combat, :end_turn)
      done = drain_end(queued)
      zones = State.zones!(done.state, "p")
      assert zones.hand == example["hand"]
      assert zones.discard == example["discard"]
      assert zones.exhaust == example["exhaust"]
      assert zones.supply == Map.get(example, "supply", [])
      assert zones.draw == example["draw_pile"]
      assert zones.retained == example["retained"]
      assert State.actor!(done.state, "p").hp == example["hp"]
    end
  end

  test "a Retain card drawn by an Ethereal Exhaust reaction earns Retain credit" do
    draw =
      Trigger.new(
        :card_exhausted,
        Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
      )

    combat =
      build(
        [card("ethereal", ethereal: true, intrinsic: [draw]), card("retained", retain: true)],
        Zones.new(hand: ["ethereal"], draw: ["retained"])
      )

    {queued, _} = Combat.step(combat, :end_turn)
    done = drain_end(queued)
    assert State.zones!(done.state, "p").retained == ["retained"]
  end

  defp card(key, options \\ []) do
    Card.new(key, Quantity.literal(:energy, 0), :skill, Program.sequence([]), options)
  end

  defp build(cards, zones) do
    copies =
      for zone <- CardMove.zones(), copy <- Map.fetch!(zones, zone), into: %{}, do: {copy, copy}

    catalog = Catalog.new(cards, copies)

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)}, 42)
      |> State.put_zones("p", Zones.new(hand: zones.hand))

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    {combat, _} = Combat.start(combat)
    state = combat.state |> State.put_zones("p", zones) |> CardAbilities.sync(catalog, "p")
    # Pause after end-turn cleanup but before the empty enemy move and next draw.
    state =
      Reactions.register(
        state,
        "enemy-boundary",
        Trigger.new(:enemy_turn_start, Program.sequence([]))
      )

    %{combat | state: state}
  end

  defp resolve_named(combat, name) do
    pending = Enum.find(combat.state.reactions.pending, &(&1.trigger == name))
    Combat.step(combat, {:reaction, pending.id})
  end

  defp drain_end(combat) do
    cond do
      combat.phase != :discard ->
        combat

      combat.state.reactions.pending != [] ->
        [id | _] = Reactions.available(combat.state)
        {next, _} = Combat.step(combat, {:reaction, id})
        drain_end(next)

      true ->
        case Combat.legal_actions(combat) do
          [{:discard, _} = action | _] ->
            {next, _} = Combat.step(combat, action)
            drain_end(next)

          _ ->
            combat
        end
    end
  end

  test "Ethereal exhausts before discard, overrides Retain and clears prior hand memory" do
    combat =
      build(
        [
          card("ethereal", ethereal: true, retain: true),
          card("normal"),
          card("retain", retain: true)
        ],
        Zones.new(hand: ["ethereal", "normal", "retain"], retained: ["ethereal"])
      )

    assert Codec.decode_card(Codec.encode_card(Catalog.card!(combat.catalog, "ethereal"))).ethereal

    {queued, trace} = Combat.step(combat, :end_turn)

    assert Combat.preview(combat, :end_turn) == %{
             observation: Combat.observe(queued),
             trace: trace
           }

    assert Enum.all?(Combat.legal_actions(queued), &match?({:reaction, _}, &1))
    [id] = Reactions.available(queued.state)
    {exhausted, _} = Combat.step(queued, {:reaction, id})
    assert State.zones!(exhausted.state, "p").exhaust == ["ethereal"]
    assert State.zones!(exhausted.state, "p").retained == []
    assert Combat.legal_actions(exhausted) == [{:discard, "normal"}]
    done = drain_end(exhausted)
    assert State.zones!(done.state, "p").hand == ["retain"]
    assert State.zones!(done.state, "p").retained == ["retain"]
    assert State.zones!(done.state, "p").discard == ["normal"]
  end

  test "Ethereal and other end-turn abilities share player-selectable order" do
    combat = build([card("a", ethereal: true), card("normal")], Zones.new(hand: ["a", "normal"]))

    state =
      Reactions.register(
        combat.state,
        "save",
        Trigger.new(
          :turn_end,
          CardMove.new("p", "a", :hand, :discard)
        )
      )

    {queued, _} = Combat.step(%{combat | state: state}, :end_turn)
    assert length(Combat.legal_actions(queued)) == 2
    assert length(Enum.uniq(Enum.map(queued.state.reactions.pending, & &1.batch))) == 1
    {saved, _} = resolve_named(queued, "save")
    [id] = Reactions.available(saved.state)
    {skipped, trace} = Combat.step(saved, {:reaction, id})
    assert Enum.any?(trace, &match?(%{op: :reaction_skipped}, &1))
    assert State.zones!(skipped.state, "p").discard == ["a"]
    assert State.zones!(skipped.state, "p").exhaust == []
  end

  test "a card's own end-turn text and Ethereal are separate orderable abilities guarded by hand location" do
    own = Target.relative(:self)

    c =
      card("a",
        ethereal: true,
        intrinsic: [
          Trigger.new(:card_turn_end, Effect.gain_block(own, Quantity.literal(:block, 3)))
        ]
      )

    combat = build([c, card("normal")], Zones.new(hand: ["a", "normal"]))
    {queued, _} = Combat.step(combat, :end_turn)
    [text, ethereal] = queued.state.reactions.pending
    assert match?(%Effect{}, text.body)
    assert match?(%CardMove{}, ethereal.body)
    {first, _} = Combat.step(queued, {:reaction, text.id})
    {first, _} = Combat.step(first, {:reaction, ethereal.id})
    assert State.actor!(first.state, "p").block == 3
    {second, _} = Combat.step(queued, {:reaction, ethereal.id})
    {second, trace} = Combat.step(second, {:reaction, text.id})
    assert State.actor!(second.state, "p").block == 0
    assert Enum.any?(trace, &match?(%{op: :reaction_skipped}, &1))
  end

  test "Exhaust-triggered end-turn draws skip end-turn text, Ethereal, discard and Retain memory" do
    own = Target.relative(:self)

    burn =
      card("new",
        ethereal: true,
        intrinsic: [
          Trigger.new(:card_turn_end, Effect.lose_hp(own, Quantity.literal(:hp, 4)))
        ]
      )

    combat =
      build(
        [card("a", ethereal: true), burn, card("normal")],
        Zones.new(hand: ["a", "normal"], draw: ["new"])
      )

    state =
      Reactions.register(
        combat.state,
        "draw-after-exhaust",
        Trigger.new(
          :card_exhausted,
          Effect.draw("p", Quantity.literal(:count, 1))
        )
      )

    {queued, _} = Combat.step(%{combat | state: state}, :end_turn)
    [id] = Reactions.available(queued.state)
    {exhausted, _} = Combat.step(queued, {:reaction, id})
    assert exhausted.ethereal_reactions == Reactions.available(exhausted.state)
    [draw_id] = Reactions.available(exhausted.state)
    preview = Combat.preview(exhausted, {:reaction, draw_id})
    assert preview.status == :requires_chance
    {drawn, _} = Combat.step(exhausted, {:reaction, draw_id})
    assert drawn.end_protected == ["new"]
    assert State.actor!(drawn.state, "p").hp == 10
    assert Combat.legal_actions(drawn) == [{:discard, "normal"}]
    assert Codec.decode_combat(Codec.encode_combat(drawn)) == drawn
    done = drain_end(drawn)
    assert State.zones!(done.state, "p").hand == ["new"]
    assert State.zones!(done.state, "p").exhaust == ["a"]
    assert State.zones!(done.state, "p").retained == []
    assert done.end_protected == []
    assert done.ethereal_reactions == []
  end

  test "the draw exception propagates through descendant reactions" do
    combat =
      build(
        [card("a", ethereal: true), card("new"), card("normal")],
        Zones.new(hand: ["a", "normal"], draw: ["new"])
      )

    state =
      combat.state
      |> Reactions.register(
        "exhaust-energy",
        Trigger.new(
          :card_exhausted,
          Effect.gain_energy("p", Quantity.literal(:energy, 1))
        )
      )
      |> Reactions.register(
        "energy-draw",
        Trigger.new(
          :energy_gained,
          Effect.draw("p", Quantity.literal(:count, 1))
        )
      )

    {queued, _} = Combat.step(%{combat | state: state}, :end_turn)
    done = drain_end(queued)
    assert State.zones!(done.state, "p").hand == ["new"]
    assert State.zones!(done.state, "p").discard == ["normal"]
  end

  test "unrelated end-turn draws do not inherit the Ethereal exception" do
    combat =
      build(
        [card("a", ethereal: true), card("new"), card("normal")],
        Zones.new(hand: ["a", "normal"], draw: ["new"])
      )

    state =
      Reactions.register(
        combat.state,
        "ordinary-draw",
        Trigger.new(
          :turn_end,
          Effect.draw("p", Quantity.literal(:count, 1))
        )
      )

    {queued, _} = Combat.step(%{combat | state: state}, :end_turn)
    {drawn, _} = resolve_named(queued, "ordinary-draw")
    assert drawn.end_protected == []
    done = drain_end(drawn)
    assert State.zones!(done.state, "p").hand == []
    assert State.zones!(done.state, "p").discard == ["normal", "new"]
  end

  test "a drawn protected card loses the exception if it leaves hand and returns" do
    own = Target.relative(:self)

    new =
      card("new",
        intrinsic: [
          Trigger.new(
            :card_drawn,
            Program.sequence([
              CardMove.new(own, CardRef.relative(:source), :hand, :discard),
              CardMove.new(own, CardRef.relative(:source), :discard, :hand)
            ])
          )
        ]
      )

    combat =
      build(
        [card("a", ethereal: true), new, card("normal")],
        Zones.new(hand: ["a", "normal"], draw: ["new"])
      )

    state =
      Reactions.register(
        combat.state,
        "draw",
        Trigger.new(
          :card_exhausted,
          Effect.draw("p", Quantity.literal(:count, 1))
        )
      )

    {queued, _} = Combat.step(%{combat | state: state}, :end_turn)
    done = drain_end(queued)
    assert State.zones!(done.state, "p").hand == []
    assert State.zones!(done.state, "p").discard == ["normal", "new"]
  end
end
