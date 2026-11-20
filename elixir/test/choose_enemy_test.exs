defmodule Spire.ChooseEnemyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    CardRef,
    Catalog,
    ChooseCards,
    ChooseEnemy,
    Choices,
    Codec,
    Combat,
    Condition,
    Effect,
    EnemyEffect,
    EnemyLayout,
    EnemySelection,
    Program,
    Quantity,
    Reactions,
    StanceChange,
    State,
    Target,
    Trigger,
    Zones
  }

  defp state do
    State.new(
      %{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "a" => Actor.new(:enemy, 5, 5),
        "b" => Actor.new(:enemy, 5, 5),
        "c" => Actor.new(:enemy, 5, 5),
        "boss" => Actor.new(:enemy, 20, 20),
        "dead" => Actor.new(:enemy, 0, 5)
      },
      42
    )
    |> EnemyLayout.put_row("c", 1)
    |> EnemyLayout.put_row("boss", 2)
    |> EnemyLayout.put_boss("boss")
    |> State.put_zones("p", Zones.new(hand: ["copy"]))
  end

  defp choice(scope) do
    selected = Target.relative(:chosen_enemy)

    effect =
      if scope == :enemy,
        do: Effect.apply_vulnerable(selected, Quantity.literal(:vulnerable, 1)),
        else:
          EnemyEffect.new(
            EnemySelection.row(selected),
            :apply_vulnerable,
            Quantity.literal(:vulnerable, 1)
          )

    ChooseEnemy.new(Target.relative(:self), scope, effect)
  end

  test "conditional choices pay first, keep the card playing, and delay cleanup and reactions" do
    for scope <- [:enemy, :enemy_row], from <- [:neutral, :calm] do
      own = Target.relative(:self)

      body =
        Program.sequence([
          Effect.gain_block(own, Quantity.literal(:block, 1)),
          Program.conditional(
            Condition.stance_is(own, :calm),
            choice(scope),
            StanceChange.new(own, :calm)
          ),
          Effect.gain_energy(own, Quantity.literal(:energy, 1))
        ])

      card = Card.new("conditional", Quantity.literal(:energy, 1), :skill, body)
      catalog = Catalog.new([card], %{"copy" => card.key})

      initial =
        state()
        |> State.put_stance("p", from)
        |> Reactions.register(
          "block",
          Trigger.new(:block_gained, Effect.gain_strength("p", Quantity.literal(:strength, 1)),
            actor: "p"
          )
        )

      assert CardPlay.legal_actions(initial, catalog, "p") == [Action.play_card("copy")]
      {next, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert State.actor!(next, "p").block == 1
      assert State.actor!(next, "p").strength == 0

      if from == :neutral do
        assert next.pending_choice == nil
        assert State.zones!(next, "p").discard == ["copy"]
        assert State.actor!(next, "p").energy == 3
        assert State.stance!(next, "p") == :calm
      else
        assert CardPlay.preview(initial, catalog, "p", Action.play_card("copy")) == %{
                 status: :requires_choice,
                 observation: State.observe(next),
                 trace: trace
               }

        assert State.actor!(next, "p").energy == 2
        assert State.zones!(next, "p").playing == ["copy"]
        assert State.zones!(next, "p").discard == []
        assert Reactions.available(next) == []
        assert CardPlay.legal_actions(next, catalog, "p") == []

        assert Choices.available(next) ==
                 if(scope == :enemy, do: ["a", "b", "boss", "c"], else: ["a", "boss", "c"])

        assert_raise ArgumentError, fn -> Choices.resolve(next, ["c"]) end
        assert_raise ArgumentError, fn -> Choices.resolve(next, "dead") end

        if scope == :enemy_row,
          do: assert_raise(ArgumentError, fn -> Choices.resolve(next, "b") end)

        waiting = Codec.decode_state(Codec.encode_state(next))
        {done, chosen_trace} = Choices.resolve(waiting, "c")

        assert Choices.preview(waiting, "c") == %{
                 observation: State.observe(done),
                 trace: chosen_trace
               }

        assert State.actor!(done, "c").vulnerable == 1
        assert State.actor!(done, "boss").vulnerable == if(scope == :enemy_row, do: 1, else: 0)
        assert State.zones!(done, "p").discard == ["copy"]
        assert State.zones!(done, "p").playing == []
        assert State.actor!(done, "p").energy == 3
        [id] = Reactions.available(done)
        {triggered, _} = Reactions.resolve(done, id)
        assert State.actor!(triggered, "p").strength == 1
      end

      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "nested chosen-enemy bindings shadow the inner choice and restore the outer continuation" do
    own = Target.relative(:self)
    selected = Target.relative(:chosen_enemy)

    body =
      ChooseEnemy.new(
        own,
        :enemy,
        Program.sequence([
          Effect.apply_weak(selected, Quantity.literal(:weak, 1)),
          ChooseEnemy.new(
            own,
            :enemy,
            Effect.apply_vulnerable(selected, Quantity.literal(:vulnerable, 1))
          ),
          Effect.gain_strength(selected, Quantity.literal(:strength, 1))
        ])
      )

    card = Card.new("nested", Quantity.literal(:energy, 1), :skill, body)
    catalog = Catalog.new([card], %{"copy" => card.key})
    {outer, _} = CardPlay.play(state(), catalog, "p", Action.play_card("copy"))
    {inner, trace} = Choices.resolve(outer, "a")
    assert Enum.count(trace, &(&1.op == :card_cleanup)) == 0
    assert State.actor!(inner, "a").weak == 1
    assert State.zones!(inner, "p").playing == ["copy"]
    assert inner.pending_choice.completion.copy == "copy"
    {done, trace} = Choices.resolve(Codec.decode_state(Codec.encode_state(inner)), "b")
    assert State.actor!(done, "a").strength == 1
    assert State.actor!(done, "a").vulnerable == 0
    assert State.actor!(done, "b").strength == 0
    assert State.actor!(done, "b").vulnerable == 1
    assert Enum.count(trace, &(&1.op == :card_cleanup)) == 1
    assert State.zones!(done, "p").discard == ["copy"]
  end

  test "enemy and physical-card decisions preserve the same completion across either nesting order" do
    own = Target.relative(:self)

    card_choice =
      ChooseCards.new(
        own,
        :hand,
        Quantity.literal(:count, 1),
        Quantity.literal(:count, 1),
        CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard)
      )

    enemy_choice = choice(:enemy)

    for first <- [:enemy, :card] do
      body =
        if first == :enemy do
          ChooseEnemy.new(own, :enemy, Program.sequence([enemy_choice.body, card_choice]))
        else
          %{card_choice | after_selection: enemy_choice}
        end

      card = Card.new("mixed", Quantity.literal(:energy, 1), :skill, body)
      idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
      catalog = Catalog.new([card, idle], %{"copy" => card.key, "idle" => "idle"})
      initial = State.put_zones(state(), "p", Zones.new(hand: ["copy", "idle"]))
      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      selection = if first == :enemy, do: "c", else: ["idle"]
      {waiting, _} = Choices.resolve(waiting, selection)
      assert waiting.pending_choice.completion.copy == "copy"
      selection = if first == :enemy, do: ["idle"], else: "c"
      {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), selection)
      assert State.actor!(done, "c").vulnerable == 1
      assert State.zones!(done, "p").discard == ["idle", "copy"]
      assert State.zones!(done, "p").playing == []
    end
  end

  test "combat and serialized worker actions expose only the active enemy choice" do
    card = Card.new("choose", Quantity.literal(:energy, 1), :skill, choice(:enemy_row))
    catalog = Catalog.new([card], %{"copy" => card.key})
    enemies = ["a", "b", "boss", "c", "dead"]

    combat =
      Combat.new(state(), catalog, "p", enemies, Map.new(enemies, &{&1, Program.sequence([])}),
        hand_size: 1
      )

    {combat, _} = Combat.start(combat)
    {waiting, _} = Combat.step(combat, {:play, Action.play_card("copy")})

    assert Combat.legal_actions(waiting) == [
             {:choose_enemy, "a"},
             {:choose_enemy, "boss"},
             {:choose_enemy, "c"}
           ]

    assert_raise ArgumentError, fn -> Combat.step(waiting, {:choose_cards, ["c"]}) end
    action = {:choose_enemy, "c"}
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    restored = Codec.decode_combat(Codec.encode_combat(waiting))
    {done, trace} = Combat.step(restored, action)
    assert Combat.preview(restored, action).observation == Combat.observe(done)
    assert Enum.count(trace, &(&1.op == :card_cleanup)) == 1
    assert done.state.pending_choice == nil
  end

  test "unknown draws after a choice stop previews after public selected effects, without leaking RNG" do
    own = Target.relative(:self)

    body =
      ChooseEnemy.new(
        own,
        :enemy,
        Program.sequence([choice(:enemy).body, Effect.draw(own, Quantity.literal(:count, 1))])
      )

    card = Card.new("draw-choice", Quantity.literal(:energy, 1), :skill, body)
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card, idle], %{"copy" => card.key, "x" => "idle", "y" => "idle"})

    waiting =
      for draw <- [["x", "y"], ["y", "x"]] do
        initial = State.put_zones(state(), "p", Zones.new(hand: ["copy"], draw: draw))
        {queued, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
        queued
      end

    previews = Enum.map(waiting, &Choices.preview(&1, "c"))
    assert length(Enum.uniq(previews)) == 1
    assert hd(previews).status == :requires_chance
    assert hd(previews).observation.actors["c"].vulnerable == 1
    assert hd(previews).observation.zones["p"].playing == ["copy"]

    for queued <- waiting do
      {done, _} = Choices.resolve(queued, "c")
      assert State.zones!(done, "p").hand == [List.last(State.zones!(queued, "p").draw)]
      assert State.zones!(done, "p").discard == ["copy"]
    end
  end

  test "choice snapshots reject stale or malformed targets and cloned workers choose independently" do
    spec = ChooseEnemy.bind_targets(choice(:enemy_row), %{self: "p"})
    {waiting, _} = Program.run(state(), spec)
    encoded = Codec.encode_state(waiting)

    tasks =
      for target <- ["a", "c"] do
        Task.async(fn -> Choices.resolve(Codec.decode_state(encoded), target) |> elem(0) end)
      end

    [first, second] = Task.await_many(tasks)
    assert State.actor!(first, "a").vulnerable == 1
    assert State.actor!(second, "a").vulnerable == 0
    assert first.rng == waiting.rng and second.rng == waiting.rng
    assert Codec.encode_state(waiting) == encoded
    doc = :json.decode(encoded)

    for bad <- [
          Map.put(doc, "schema_version", 29),
          put_in(doc, ["payload", "pending_choice", "candidates"], ["b", "boss", "c"]),
          put_in(doc, ["payload", "pending_choice", "maximum"], 2),
          put_in(doc, ["payload", "actors", "c", "hp"], 0)
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    assert Codec.decode_rule(Codec.encode_rule(spec)) == spec

    old =
      :json.decode(Codec.encode_combat_action({:choose_enemy, "a"}))
      |> Map.put("schema_version", 1)

    assert_raise ArgumentError, fn ->
      Codec.decode_combat_action(IO.iodata_to_binary(:json.encode(old)))
    end

    none =
      state()
      |> Map.update!(
        :actors,
        &Map.new(&1, fn {id, actor} ->
          {id, if(actor.role == :enemy, do: %{actor | hp: 0}, else: actor)}
        end)
      )

    {same, trace} = Program.run(none, spec)
    assert same == none
    assert hd(trace).op == :choice_skipped
  end
end
