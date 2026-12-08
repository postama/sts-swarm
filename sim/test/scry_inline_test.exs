defmodule Spire.ScryInlineTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardFilter,
    CardPlay,
    CardRef,
    Catalog,
    Choices,
    Codec,
    Combat,
    Condition,
    Die,
    Effect,
    FinishScry,
    Power,
    PowerChange,
    Program,
    Quantity,
    Scry,
    State,
    Target,
    TurnStats,
    Zones
  }

  defp own, do: Target.relative(:self)
  defp count(n), do: Quantity.literal(:count, n)
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp parent(n),
    do:
      Card.new(
        "parent",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([Scry.new(own(), count(n)), Effect.draw(own(), count(1))])
      )

  defp state(zones, enemies \\ 1, hp \\ 40) do
    actors =
      Map.new(1..enemies, &{"e#{&1}", Actor.new(:enemy, hp, 40)})
      |> Map.put("p", Actor.new(:player, 10, 10))

    State.new(actors, 42) |> State.put_zones("p", zones)
  end

  defp auto do
    hit = fn n ->
      Program.hits(own(), [Target.relative(:target)], [Quantity.literal(:damage, n)])
    end

    inline =
      Program.sequence([
        Program.snapshot(
          Quantity.card_count(
            own(),
            :scry,
            CardFilter.all([])
          ),
          Effect.gain_block(own(), Quantity.as(:block, Quantity.saved(:count)))
        ),
        Autoplay.new(own(), CardRef.relative(:source), :scry, body: hit.(6))
      ])

    Card.new("auto", Quantity.literal(:energy, 0), :attack, hit.(1),
      target: :enemy,
      on_scry_discard: inline,
      intrinsic: [
        Spire.Trigger.new(:scry_discarded, Effect.lose_hp(own(), Quantity.literal(:hp, 9)))
      ]
    )
  end

  test "an inline forced play precedes later discards and the parent's draw; staged copies and mechanics are public" do
    catalog =
      Catalog.new(
        [parent(2), auto(), idle()],
        %{"p" => "parent", "auto" => "auto", "later" => "idle", "hidden" => "idle"}
      )

    initial = state(Zones.new(hand: ["p"], draw: ["hidden", "later", "auto"]), 2)
    initial = %{initial | die: %Die{initial: 3, face: 3, locked: true}}

    combat =
      Combat.new(
        initial,
        catalog,
        "p",
        ["e1", "e2"],
        %{"e1" => Program.sequence([]), "e2" => Program.sequence([])},
        phase: :play,
        turn: 1
      )

    {looking, _} = Combat.step(combat, {:play, Action.play_card("p")})
    {targeting, _} = Combat.step(looking, {:choose_scry_discards, ["auto", "later"]})
    zones = State.zones!(targeting.state, "p")
    assert zones.scry == ["auto", "later"]
    assert zones.draw == ["hidden"]
    assert zones.discard == []
    assert zones.playing == ["p"]
    assert State.actor!(targeting.state, "p").block == 2
    assert Condition.evaluate(Condition.card_in("p", "later", :scry), targeting.state)
    assert Enum.sort(Map.keys(Combat.observe(targeting).cards)) == ["auto", "later", "p"]
    assert Combat.observe(targeting).state.zones["p"].scry == ["auto", "later"]
    assert Combat.legal_actions(targeting) == [{:choose_enemy, "e1"}, {:choose_enemy, "e2"}]
    targeting = Codec.decode_combat(Codec.encode_combat(targeting))
    preview = Combat.preview(targeting, {:choose_enemy, "e2"})
    assert preview.status == :requires_chance
    assert preview.blocked_effect.op == :draw
    assert preview.observation.state.zones["p"].scry == []
    assert preview.observation.state.zones["p"].discard == ["auto", "later"]
    assert preview.observation.state.zones["p"].playing == ["p"]
    {done, trace} = Combat.step(targeting, {:choose_enemy, "e2"})
    assert State.actor!(done.state, "e2").hp == 34
    assert State.actor!(done.state, "e1").hp == 40
    assert State.zones!(done.state, "p").hand == ["hidden"]
    assert State.zones!(done.state, "p").discard == ["auto", "later", "p"]
    assert State.zones!(done.state, "p").scry == []
    assert TurnStats.get(done.state, "p").cards_played == 2
    assert TurnStats.get(done.state, "p").attacks_played == 1
    assert done.state.reactions.pending == []

    assert Enum.find_index(trace, &match?(%{op: :card_cleanup, card: "auto"}, &1)) <
             Enum.find_index(trace, &match?(%{op: :move_card, card: "later"}, &1))
  end

  test "a lethal inline card returns unprocessed staged copies without running their printed callbacks or the outer draw" do
    later =
      Card.new("later", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        on_scry_discard: Effect.gain_block(own(), Quantity.literal(:block, 9))
      )

    catalog =
      Catalog.new(
        [parent(2), auto(), later, idle()],
        %{"p" => "parent", "auto" => "auto", "later" => "later", "hidden" => "idle"}
      )

    initial = state(Zones.new(hand: ["p"], draw: ["hidden", "later", "auto"]), 1, 1)
    {looking, _} = CardPlay.play(initial, catalog, "p", Action.play_card("p"))
    {won, trace} = Choices.resolve(looking, ["auto", "later"], combat: true)

    assert Choices.preview(looking, ["auto", "later"], combat: true) == %{
             observation: State.observe(won),
             trace: trace
           }

    assert State.outcome(won) == :won
    assert State.actor!(won, "p").block == 2
    assert State.zones!(won, "p").discard == ["auto", "later", "p"]
    assert State.zones!(won, "p").scry == []
    assert State.zones!(won, "p").playing == []
    assert State.zones!(won, "p").draw == ["hidden"]
    assert TurnStats.get(won, "p").cards_played == 2
    assert Enum.any?(trace, &match?(%{op: :finish_scry_discards, returned: ["later"]}, &1))
    refute Enum.any?(trace, &(&1.op == :draw))
  end

  test "nested Scry finishes only its own holding set before the outer discard sequence resumes" do
    nested =
      Card.new("nested", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        on_scry_discard:
          Autoplay.new(own(), CardRef.relative(:source), :scry, body: Scry.new(own(), count(1)))
      )

    inner =
      Card.new("inner", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        on_scry_discard: Effect.gain_energy(own(), Quantity.literal(:energy, 1))
      )

    catalog =
      Catalog.new([parent(2), nested, inner, idle()], %{
        "p" => "parent",
        "nested" => "nested",
        "inner" => "inner",
        "later" => "idle",
        "hidden" => "idle"
      })

    initial = state(Zones.new(hand: ["p"], draw: ["hidden", "inner", "later", "nested"]))
    {outer, _} = CardPlay.play(initial, catalog, "p", Action.play_card("p"))
    {inner_look, _} = Choices.resolve(outer, ["nested", "later"], combat: true)
    assert State.zones!(inner_look, "p").scry == ["later"]
    assert State.zones!(inner_look, "p").playing == ["p", "nested"]
    assert inner_look.pending_choice.candidates == ["inner"]
    inner_look = Codec.decode_state(Codec.encode_state(inner_look))
    {done, trace} = Choices.resolve(inner_look, ["inner"], combat: true)
    cleanup = Enum.find(trace, &match?(%{op: :card_cleanup, card: "nested"}, &1))
    assert cleanup.movement.before.scry == ["later"]
    assert State.zones!(done, "p").scry == []
    assert State.zones!(done, "p").discard == ["inner", "nested", "later", "p"]
    assert State.zones!(done, "p").hand == ["hidden"]
    assert State.actor!(done, "p").energy == 1
    assert TurnStats.get(done, "p").cards_played == 2
  end

  test "play blocks leave an inline autoplay discarded while remaining discards and the parent continuation finish" do
    catalog = Catalog.new([auto(), idle()], %{"auto" => "auto", "later" => "idle"})
    initial = state(Zones.new(draw: ["later", "auto"])) |> Spire.CardAbilities.sync(catalog, "p")
    block = Power.new("block", [], restriction: Spire.PowerRestriction.block_card_play())
    {initial, _} = Program.run(initial, PowerChange.new(:apply_power, "p", block, count(1)))

    rule =
      Program.sequence([
        Scry.new("p", count(2)),
        Effect.gain_energy("p", Quantity.literal(:energy, 2))
      ])

    {looking, _} = Program.run(initial, rule, catalog: catalog)
    {done, trace} = Choices.resolve(looking, ["auto", "later"], combat: true)
    assert State.zones!(done, "p").discard == ["auto", "later"]
    assert State.zones!(done, "p").scry == []
    assert State.actor!(done, "p").energy == 2
    assert State.actor!(done, "e1").hp == 40
    assert TurnStats.get(done, "p").cards_played == 0
    assert Enum.any?(trace, &match?(%{op: :autoplay_skipped, reason: :card_play_blocked}, &1))
    assert length(done.reactions.pending) == 1
  end

  test "strict card and state exchange preserves inline mechanics and unique physical holding copies" do
    card = auto()
    assert Codec.decode_card(Codec.encode_card(card)) == card
    assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    document = Codec.encode_card(card) |> :json.decode()
    bad = update_in(document, ["payload"], &Map.delete(&1, "on_scry_discard"))

    assert_raise ArgumentError, fn ->
      Codec.decode_card(IO.iodata_to_binary(:json.encode(bad)))
    end

    assert_raise ArgumentError, fn -> Zones.new(scry: ["a"], discard: ["a"]) end
    finish = FinishScry.new("p", ["a", "b"])
    assert Codec.decode_rule(Codec.encode_rule(finish)) == finish
    initial = state(Zones.new(scry: ["a", "b", "nested"]))
    {done, _} = Program.run(initial, finish)
    assert State.zones!(done, "p").scry == ["nested"]
    assert State.zones!(done, "p").discard == ["a", "b"]
  end
end
