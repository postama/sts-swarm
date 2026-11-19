defmodule Spire.ChoicesTest do
  use ExUnit.Case, async: true
  @fixtures __DIR__ |> Path.join("fixtures/choices.json") |> File.read!() |> :json.decode()

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    CardRef,
    Catalog,
    ChooseCards,
    Choices,
    Codec,
    Combat,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  defp state(zones),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 20, 20)},
        42
      )
      |> State.put_zones("p", zones)

  defp select(minimum \\ 1, maximum \\ 1) do
    ChooseCards.new(
      "p",
      :hand,
      Quantity.literal(:count, minimum),
      Quantity.literal(:count, maximum),
      CardMove.new("p", CardRef.relative(:chosen), :hand, :exhaust)
    )
  end

  test "16 Python hand/bound cases agree on all legal selections and resulting plays" do
    for example <- @fixtures["cases"] do
      owner = Target.relative(:self)

      choice =
        ChooseCards.new(
          owner,
          :hand,
          Quantity.literal(:count, example["minimum"]),
          Quantity.literal(:count, example["maximum"]),
          CardMove.new(owner, CardRef.relative(:chosen), :hand, :exhaust)
        )

      c =
        Card.new(
          "play",
          Quantity.literal(:energy, 1),
          :skill,
          Program.sequence([
            choice,
            Effect.gain_energy(owner, Quantity.literal(:energy, 1))
          ])
        )

      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

      catalog =
        Catalog.new([c, idle], Map.put(Map.new(example["hand"], &{&1, "idle"}), "play", "play"))

      initial = state(Zones.new(hand: ["play" | example["hand"]]))
      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("play"))
      selections = if waiting.pending_choice, do: Choices.available(waiting), else: [[]]
      assert selections == Enum.map(example["results"], & &1["selected"])

      for result <- example["results"] do
        done =
          if waiting.pending_choice do
            {done, _} = Choices.resolve(waiting, result["selected"])
            done
          else
            waiting
          end

        assert State.zones!(done, "p").hand == result["hand"]
        assert State.zones!(done, "p").discard == result["discard"]
        assert State.zones!(done, "p").exhaust == result["exhaust"]
        assert State.actor!(done, "p").energy == result["energy"]
      end
    end
  end

  test "printed effects suspend and resume with exact resources, movement and deferred reactions" do
    initial = state(Zones.new(hand: ["a", "b"], retained: ["b"]))

    initial =
      Reactions.register(
        initial,
        "on-exhaust",
        Trigger.new(
          :card_exhausted,
          Effect.gain_block("p", Quantity.literal(:block, 5))
        )
      )

    rule =
      Program.sequence([
        Effect.gain_block("p", Quantity.literal(:block, 2)),
        select(),
        Effect.gain_energy("p", Quantity.as(:energy, Quantity.resource("p", :exhaust_count)))
      ])

    {waiting, trace} = Program.run(initial, rule)

    assert Program.preview(initial, rule) == %{
             status: :requires_choice,
             observation: State.observe(waiting),
             trace: trace
           }

    assert State.actor!(waiting, "p").block == 2
    assert Choices.available(waiting) == [["a"], ["b"]]
    assert State.actor!(waiting, "p").energy == 3
    assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    {done, trace} = Choices.resolve(waiting, ["b"])
    assert Choices.preview(waiting, ["b"]) == %{observation: State.observe(done), trace: trace}
    assert State.zones!(done, "p").exhaust == ["b"]
    assert State.zones!(done, "p").retained == []
    assert State.actor!(done, "p").energy == 4
    assert State.actor!(done, "p").block == 2
    [id] = Reactions.available(done)
    {reacted, _} = Reactions.resolve(done, id)
    assert State.actor!(reacted, "p").block == 7
    assert State.zones!(initial, "p").hand == ["a", "b"]
  end

  test "bounded canonical subsets include optional zero and reject duplicates, foreign copies and reorderings" do
    initial = state(Zones.new(hand: ["a", "b", "c"]))
    {waiting, _} = Program.run(initial, select(0, 2))

    assert Choices.available(waiting) == [
             [],
             ["a"],
             ["b"],
             ["c"],
             ["a", "b"],
             ["a", "c"],
             ["b", "c"]
           ]

    for invalid <- [["a", "a"], ["c", "a"], ["missing"], ["a", "b", "c"]] do
      assert_raise ArgumentError, fn -> Choices.resolve(waiting, invalid) end
    end

    {done, _} = Choices.resolve(waiting, [])
    assert State.zones!(done, "p").hand == ["a", "b", "c"]
    assert done.pending_choice == nil

    assert_raise ArgumentError, fn ->
      Program.run(waiting, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
    end
  end

  test "an empty source skips the impossible effect and short sources clamp the required count" do
    rule = Program.sequence([select(2, 2), Effect.gain_energy("p", Quantity.literal(:energy, 1))])
    {empty, trace} = Program.run(state(Zones.new()), rule)
    assert empty.pending_choice == nil
    assert State.actor!(empty, "p").energy == 4
    assert Enum.any?(trace, &match?(%{op: :choice_skipped}, &1))
    {one, _} = Program.run(state(Zones.new(hand: ["a"])), rule)
    assert Choices.available(one) == [["a"]]
    assert one.pending_choice.minimum == 1
    assert one.pending_choice.maximum == 1
  end

  test "repeat counts snapshot before choices and all outer continuation effects execute once" do
    initial = state(Zones.new(hand: ["a", "b", "c"]))
    repeated = Program.repeat(Quantity.resource("p", :hand_count), select())
    rule = Program.sequence([repeated, Effect.gain_block("p", Quantity.literal(:block, 2))])
    {waiting, _} = Program.run(initial, rule)

    done =
      Enum.reduce(["a", "b", "c"], waiting, fn copy, state ->
        assert Codec.decode_state(Codec.encode_state(state)) == state
        {next, _} = Choices.resolve(state, [copy])
        next
      end)

    assert done.pending_choice == nil
    assert State.zones!(done, "p").exhaust == ["a", "b", "c"]
    assert State.actor!(done, "p").block == 2
  end

  test "draw-then-choose sees the newly drawn cards and preview stops before their identity" do
    initial = state(Zones.new(hand: ["old"], draw: ["new"]))
    rule = Program.sequence([Effect.draw("p", Quantity.literal(:count, 1)), select()])
    assert Program.preview(initial, rule).status == :requires_chance
    {waiting, _} = Program.run(initial, rule)
    assert Choices.available(waiting) == [["old"], ["new"]]
    {done, _} = Choices.resolve(waiting, ["new"])
    assert State.zones!(done, "p").hand == ["old"]
  end

  test "playing card stays outside the hand and cleanup waits until all printed text finishes" do
    owner = Target.relative(:self)

    choice =
      ChooseCards.new(
        owner,
        :hand,
        Quantity.literal(:count, 1),
        Quantity.literal(:count, 1),
        CardMove.new(owner, CardRef.relative(:chosen), :hand, :exhaust)
      )

    card =
      Card.new(
        "choose",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([choice, Effect.gain_block(owner, Quantity.literal(:block, 2))])
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card, idle], %{"played" => "choose", "a" => "idle", "b" => "idle"})
    initial = state(Zones.new(hand: ["played", "a", "b"]))

    initial =
      Reactions.register(
        initial,
        "on-exhaust",
        Trigger.new(
          :card_exhausted,
          Effect.draw("p", Quantity.literal(:count, 1))
        )
      )

    {waiting, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("played"))

    assert CardPlay.preview(initial, catalog, "p", Action.play_card("played")) ==
             %{status: :requires_choice, observation: State.observe(waiting), trace: trace}

    assert State.zones!(waiting, "p").playing == ["played"]
    assert State.zones!(waiting, "p").discard == []
    assert State.actor!(waiting, "p").energy == 2
    assert CardPlay.legal_actions(waiting, catalog, "p") == []
    assert Choices.available(waiting) == [["a"], ["b"]]
    assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
    {done, _} = Choices.resolve(waiting, ["b"])
    assert State.actor!(done, "p").block == 2
    assert State.zones!(done, "p").discard == ["played"]
    assert State.zones!(done, "p").playing == []
    [id] = Reactions.available(done)
    {drawn, _} = Reactions.resolve(done, id)
    assert State.zones!(drawn, "p").hand == ["a", "played"]
  end

  test "pending printed choices take precedence over already queued reactions and serialize combat actions" do
    choice = select()

    c =
      Card.new(
        "choose",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Effect.gain_block("p", Quantity.literal(:block, 1)),
          choice
        ])
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([c, idle], %{"played" => "choose", "a" => "idle"})

    combat =
      Combat.new(
        state(Zones.new(hand: ["played", "a"])),
        catalog,
        "p",
        ["e"],
        %{"e" => Program.sequence([])},
        hand_size: 1
      )

    {combat, _} = Combat.start(combat)
    s = Reactions.register(combat.state, "gain", Trigger.new(:block_gained, Program.sequence([])))
    {waiting, _} = Combat.step(%{combat | state: s}, {:play, Action.play_card("played")})
    assert waiting.state.reactions.pending != []
    assert Reactions.available(waiting.state) == []
    assert Combat.legal_actions(waiting) == [{:choose_cards, ["a"]}]
    action = {:choose_cards, ["a"]}
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    restored = Codec.decode_combat(Codec.encode_combat(waiting))
    assert restored == waiting
    {done, trace} = Combat.step(restored, action)
    assert Combat.preview(waiting, action) == %{observation: Combat.observe(done), trace: trace}
    assert Enum.all?(Combat.legal_actions(done), &match?({:reaction, _}, &1))
  end

  test "a reaction can suspend for a choice and later resume its own effects" do
    s = state(Zones.new(hand: ["a"]))

    s =
      Reactions.register(
        s,
        "choose",
        Trigger.new(
          :turn_start,
          Program.sequence([select(), Effect.gain_energy("p", Quantity.literal(:energy, 1))])
        )
      )

    queued = Reactions.record(s, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
    [id] = Reactions.available(queued)
    {waiting, trace} = Reactions.resolve(queued, id)

    assert Reactions.preview(queued, id) == %{
             status: :requires_choice,
             observation: State.observe(waiting),
             trace: trace
           }

    {done, _} = Choices.resolve(waiting, ["a"])
    assert State.actor!(done, "p").energy == 4
  end

  test "Ethereal draw protection persists across an intervening chosen-card decision" do
    ethereal =
      Card.new("ethereal", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        ethereal: true
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new([ethereal, idle], %{"e-card" => "ethereal", "normal" => "idle", "new" => "idle"})

    combat =
      Combat.new(
        state(Zones.new(hand: ["e-card", "normal"])),
        catalog,
        "p",
        ["e"],
        %{"e" => Program.sequence([])},
        hand_size: 1
      )

    {combat, _} = Combat.start(combat)
    zones = %{State.zones!(combat.state, "p") | draw: ["new"]}

    s =
      combat.state
      |> State.put_zones("p", zones)
      |> Reactions.register(
        "exhaust",
        Trigger.new(
          :card_exhausted,
          Program.sequence([select(0, 1), Effect.draw("p", Quantity.literal(:count, 1))])
        )
      )

    {combat, _} = Combat.step(%{combat | state: s}, :end_turn)
    [id] = Reactions.available(combat.state)
    {combat, _} = Combat.step(combat, {:reaction, id})
    [id] = Reactions.available(combat.state)
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert combat.state.pending_choice.ethereal
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    assert Combat.legal_actions(combat) == [{:choose_cards, []}, {:choose_cards, ["normal"]}]
    assert Combat.preview(combat, {:choose_cards, []}).status == :requires_chance
    {combat, _} = Combat.step(combat, {:choose_cards, []})
    assert combat.end_protected == ["new"]
    assert Combat.legal_actions(combat) == [{:discard, "normal"}]
  end

  test "nested pauses preserve the playing-card completion until the final decision" do
    c =
      Card.new(
        "twice",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([select(), select()])
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([c, idle], %{"played" => "twice", "a" => "idle", "b" => "idle"})

    {first, _} =
      CardPlay.play(
        state(Zones.new(hand: ["played", "a", "b"])),
        catalog,
        "p",
        Action.play_card("played")
      )

    {second, _} = Choices.resolve(first, ["a"])
    assert second.pending_choice.completion.copy == "played"
    assert State.zones!(second, "p").playing == ["played"]
    assert Codec.decode_state(Codec.encode_state(second)) == second
    {done, _} = Choices.resolve(second, ["b"])
    assert done.pending_choice == nil
    assert State.zones!(done, "p").exhaust == ["a", "b"]
    assert State.zones!(done, "p").discard == ["played"]
  end

  test "worker decoding rejects invented candidates and weakened required bounds" do
    {waiting, _} = Program.run(state(Zones.new(hand: ["a"])), select())
    document = Codec.encode_state(waiting) |> :json.decode()

    for bad <- [
          put_in(document, ["payload", "pending_choice", "candidates"], ["hidden"]),
          put_in(document, ["payload", "pending_choice", "minimum"], 0)
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
      end
    end
  end
end
