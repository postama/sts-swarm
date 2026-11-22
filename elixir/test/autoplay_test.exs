defmodule Spire.AutoplayTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardFilter,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Effect,
    FinishCard,
    Power,
    PowerChange,
    Program,
    Quantity,
    Scry,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  defp count(n), do: Quantity.literal(:count, n)

  defp state(zones, enemies \\ 1) do
    actors =
      Map.new(1..enemies, &{"e#{&1}", Actor.new(:enemy, 40, 40)})
      |> Map.put("p", Actor.new(:player, 10, 10))

    State.new(actors, 42) |> State.put_zones("p", zones)
  end

  defp hit(damage), do: Program.hits(Target.relative(:self), [Target.relative(:target)], [damage])

  defp attack,
    do:
      Card.new("attack", Quantity.literal(:energy, 3), :attack, hit(Quantity.literal(:damage, 1)),
        target: :enemy
      )

  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "public source zones play freely through ordinary hit modifiers, cleanup and lifecycle facts" do
    for from <- [:hand, :discard, :exhaust, :scry] do
      catalog = Catalog.new([attack()], %{"copy" => "attack"})
      zones = Zones.new([{from, ["copy"]}])

      initial =
        state(zones)
        |> State.put_actor("p", Actor.new(:player, 10, 10, strength: 2, weak: 1))
        |> State.put_actor("e1", Actor.new(:enemy, 40, 40, vulnerable: 1))

      rule = Autoplay.new("p", "copy", from)
      {done, trace} = Program.run(initial, rule, catalog: catalog, combat: true)
      assert State.actor!(done, "p").energy == 0
      assert State.actor!(done, "e1").hp == 37
      assert State.actor!(done, "p").weak == 0
      assert State.actor!(done, "e1").vulnerable == 0
      assert State.zones!(done, "p").discard == ["copy"]
      assert State.zones!(done, "p").playing == []
      assert TurnStats.get(done, "p").cards_played == 1
      assert TurnStats.get(done, "p").attacks_played == 1

      assert Program.preview(initial, rule, catalog: catalog, combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    end
  end

  test "multiple enemies require a scoped choice and the modified body affects only this play" do
    catalog = Catalog.new([attack()], %{"copy" => "attack"})
    initial = state(Zones.new(discard: ["copy"]), 2)
    override = hit(Quantity.add(Quantity.literal(:damage, 1), Quantity.literal(:damage, 5)))
    rule = Autoplay.new("p", "copy", :discard, body: override)
    {waiting, _} = Program.run(initial, rule, catalog: catalog, combat: true)
    assert Choices.available(waiting) == ["e1", "e2"]
    assert State.zones!(waiting, "p").discard == ["copy"]

    {done, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e2", combat: true)

    assert Choices.preview(waiting, "e2", combat: true) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert State.actor!(done, "e1").hp == 40
    assert State.actor!(done, "e2").hp == 34

    {again, _} =
      Program.run(done, Autoplay.new("p", "copy", :discard, target: "e1"),
        catalog: catalog,
        combat: true
      )

    assert State.actor!(again, "e1").hp == 39
    assert Catalog.card!(catalog, "copy").body == attack().body
    assert TurnStats.get(again, "p").attacks_played == 2
  end

  test "nested Scry keeps both physical cards playing, cleans up the inner card before outer draw, and records each play once" do
    inner =
      Card.new(
        "inner",
        Quantity.literal(:energy, 3),
        :skill,
        Scry.new(Target.relative(:self), count(1))
      )

    outer =
      Card.new(
        "outer",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Autoplay.new(Target.relative(:self), "child", :discard),
          Effect.draw(Target.relative(:self), count(1))
        ])
      )

    catalog =
      Catalog.new([inner, outer, idle()], %{
        "parent" => "outer",
        "child" => "inner",
        "top" => "idle"
      })

    initial = state(Zones.new(hand: ["parent"], discard: ["child"], draw: ["top"]))
    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("parent"))
    assert State.zones!(waiting, "p").playing == ["parent", "child"]
    assert TurnStats.get(waiting, "p").cards_played == 0
    waiting = Codec.decode_state(Codec.encode_state(waiting))
    {done, trace} = Choices.resolve(waiting, [], combat: true)
    assert State.zones!(done, "p").hand == ["top"]
    assert State.zones!(done, "p").discard == ["child", "parent"]
    assert State.zones!(done, "p").playing == []
    assert TurnStats.get(done, "p").cards_played == 2
    assert TurnStats.get(done, "p").skills_played == 2

    assert Enum.find_index(trace, &match?(%{op: :card_cleanup, card: "child"}, &1)) <
             Enum.find_index(trace, &(&1.op == :draw))

    assert Enum.count(trace, &(&1.op == :card_cleanup)) == 2
  end

  test "a forced child's target choice and Scry choice both precede its cleanup and outer continuation" do
    child =
      Card.new(
        "child",
        Quantity.literal(:energy, 3),
        :attack,
        Program.sequence([
          hit(Quantity.literal(:damage, 2)),
          Scry.new(Target.relative(:self), count(1))
        ]),
        target: :enemy
      )

    parent =
      Card.new(
        "parent",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Autoplay.new(Target.relative(:self), "c", :discard),
          Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 3))
        ])
      )

    catalog =
      Catalog.new([child, parent, idle()], %{"c" => "child", "p" => "parent", "top" => "idle"})

    {targeting, _} =
      CardPlay.play(
        state(Zones.new(hand: ["p"], discard: ["c"], draw: ["top"]), 2),
        catalog,
        "p",
        Action.play_card("p")
      )

    {looking, _} = Choices.resolve(targeting, "e2", combat: true)
    assert State.actor!(looking, "e2").hp == 38
    assert State.actor!(looking, "p").block == 0
    assert State.zones!(looking, "p").playing == ["p", "c"]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(looking)), [], combat: true)
    assert State.actor!(done, "p").block == 3
    assert State.zones!(done, "p").discard == ["c", "p"]
    assert TurnStats.get(done, "p").attacks_played == 1
    assert TurnStats.get(done, "p").skills_played == 1
  end

  test "unplayable cards, independent no-play Powers and hand requirements skip free play without charging or moving" do
    locked =
      Card.new("locked", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
        playable: false
      )

    requirement = %{
      attack()
      | key: "requirement",
        play_condition:
          Spire.Condition.compare(
            :eq,
            Quantity.card_count(
              Spire.Target.relative(:self),
              :hand,
              CardFilter.negate(CardFilter.kind(:skill))
            ),
            Quantity.conditional(
              Spire.Condition.card_in(
                Spire.Target.relative(:self),
                Spire.CardRef.relative(:source),
                :hand
              ),
              Quantity.literal(:count, 1),
              Quantity.literal(:count, 0)
            )
          )
    }

    catalog =
      Catalog.new([attack(), locked, requirement], %{
        "a" => "attack",
        "locked" => "locked",
        "r" => "requirement"
      })

    initial = state(Zones.new(hand: ["a"], discard: ["locked", "r"]))

    for {copy, reason} <- [{"locked", :unplayable}, {"r", :hand_requirement}] do
      {done, trace} = Program.run(initial, Autoplay.new("p", copy, :discard), catalog: catalog)
      assert done == initial
      assert hd(trace).reason == reason
    end

    power = Power.new("no-more", [], restriction: Spire.PowerRestriction.block_card_play())
    {blocked, _} = Program.run(initial, PowerChange.new(:apply_power, "p", power, count(1)))
    {done, trace} = Program.run(blocked, Autoplay.new("p", "a", :hand), catalog: catalog)
    assert done == blocked
    assert hd(trace).reason == :card_play_blocked
  end

  test "retention context belongs to the free copy, including explicit body overrides inside a retained parent's scope" do
    bonus = Quantity.as(:damage, Quantity.scale(Quantity.played_card(:retained_last_turn), 2))
    inner_body = hit(Quantity.add(Quantity.literal(:damage, 1), bonus))

    for retained <- [[], ["child"]] do
      outer =
        Card.new(
          "outer",
          Quantity.literal(:energy, 0),
          :skill,
          Autoplay.new(Target.relative(:self), "child", :hand, body: inner_body)
        )

      catalog = Catalog.new([outer, attack()], %{"parent" => "outer", "child" => "attack"})
      initial = state(Zones.new(hand: ["parent", "child"], retained: ["parent" | retained]))
      {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("parent"))
      assert State.actor!(done, "e1").hp == if(retained == [], do: 39, else: 37)
      assert State.zones!(done, "p").retained == []
    end
  end

  test "free cleanup runs after lethal victory while remaining printed effects are interrupted" do
    catalog = Catalog.new([attack()], %{"copy" => "attack"})

    initial =
      state(Zones.new(discard: ["copy"])) |> State.put_actor("e1", Actor.new(:enemy, 1, 40))

    rule =
      Program.sequence([
        Autoplay.new("p", "copy", :discard),
        Effect.gain_block("p", Quantity.literal(:block, 3))
      ])

    {won, trace} = Program.run(initial, rule, catalog: catalog, combat: true)
    assert State.outcome(won) == :won
    assert State.actor!(won, "p").block == 0
    assert State.zones!(won, "p").playing == []
    assert State.zones!(won, "p").discard == ["copy"]
    assert TurnStats.get(won, "p").cards_played == 1

    assert Program.preview(initial, rule, catalog: catalog, combat: true) == %{
             observation: State.observe(won),
             trace: trace
           }
  end

  test "Power stack context binds an override while its new card context stays scoped to the forced copy" do
    bonus = Quantity.as(:damage, Quantity.power(:stacks))
    retention = Quantity.as(:damage, Quantity.played_card(:retained_last_turn))

    body =
      Autoplay.new(Target.relative(:self), "copy", :discard,
        body: hit(Quantity.add(bonus, retention))
      )

    power =
      Power.new("source", [Trigger.new(:card_discarded, body, actor: Target.relative(:self))])

    catalog = Catalog.new([attack(), idle()], %{"copy" => "attack", "held" => "idle"})
    initial = state(Zones.new(hand: ["held"], retained: ["held"], discard: ["copy"]))
    {initial, _} = Program.run(initial, PowerChange.new(:apply_power, "p", power, count(2)))

    queued =
      Spire.Reactions.record(initial, Spire.Event.new(:card_discarded, "p", count(1), "held"))

    [id] = Spire.Reactions.available(queued)
    {done, _} = Spire.Reactions.resolve(queued, id, catalog: catalog, combat: true)
    assert State.actor!(done, "e1").hp == 38
    assert State.zones!(done, "p").retained == ["held"]
    assert TurnStats.get(done, "p").cards_played == 1
  end

  test "cleanup preserves printed relocation and normal Power/Exhaust destinations" do
    for destination <- [:draw, :exhaust, :powers] do
      kind = if destination == :powers, do: :power, else: :skill

      card =
        Card.new("card", Quantity.literal(:energy, 3), kind, Program.sequence([]),
          destination: destination
        )

      catalog = Catalog.new([card], %{"copy" => "card"})

      {done, _} =
        Program.run(state(Zones.new(discard: ["copy"])), Autoplay.new("p", "copy", :discard),
          catalog: catalog
        )

      assert Map.fetch!(State.zones!(done, "p"), destination) == ["copy"]
      assert TurnStats.get(done, "p").cards_played == 1
    end

    own = Target.relative(:self)

    relocated =
      Card.new(
        "relocated",
        Quantity.literal(:energy, 3),
        :skill,
        Spire.CardMove.new(own, Spire.CardRef.relative(:source), :playing, :draw)
      )

    catalog = Catalog.new([relocated], %{"copy" => "relocated"})

    {done, trace} =
      Program.run(
        state(Zones.new(discard: ["copy"])),
        Autoplay.new("p", "copy", :discard),
        catalog: catalog,
        combat: true
      )

    assert State.zones!(done, "p").draw == ["copy"]
    assert State.zones!(done, "p").known_top == ["copy"]
    assert State.zones!(done, "p").playing == []
    assert TurnStats.get(done, "p").cards_played == 1
    assert Enum.any?(trace, &match?(%{op: :card_cleanup, movement: nil, destination: :draw}, &1))
  end

  test "worker payloads preserve the free scope and reject payment modes or invalid finish metadata" do
    rule =
      Autoplay.new(Target.relative(:self), Spire.CardRef.relative(:source), :discard,
        body: hit(Quantity.literal(:damage, 6))
      )

    trigger = Trigger.new(:scry_discarded, rule)
    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger
    finish = FinishCard.new("p", "copy", :attack, :discard)
    assert Codec.decode_rule(Codec.encode_rule(finish)) == finish
    document = Autoplay.new("p", "copy", :discard) |> Codec.encode_rule() |> :json.decode()
    bad = put_in(document, ["payload", "energy_cost"], "normal")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    assert_raise ArgumentError, fn -> apply(Autoplay, :new, ["p", "copy", :playing]) end
    assert_raise ArgumentError, fn -> apply(FinishCard, :new, ["p", "copy", :attack, :hand]) end

    assert_raise ArgumentError, fn ->
      Program.run(state(Zones.new(discard: ["copy"])), Autoplay.new("p", "copy", :discard))
    end
  end
end
