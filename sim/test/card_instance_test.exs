defmodule Spire.CardInstanceTest do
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
    Combat,
    Die,
    Effect,
    Program,
    Quantity,
    Scry,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.Cards

  defp initial do
    State.new(
      %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 20, 20)},
      42
    )
    |> State.put_zones("p", Zones.new())
  end

  defp attack(amount) do
    body =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, amount)
      ])

    Card.new("template", Quantity.literal(:energy, 0), :attack, body, target: :enemy)
  end

  test "384 actual Python queue paths also execute with definitions entirely local to the state" do
    assert Spire.QueuedPlayFixture.verify("queued_plays", nil, nil, local_definitions: true) ==
             384
  end

  test "deterministic allocation skips collisions and keeps prototypes and independent worlds immutable" do
    catalog = Catalog.new([attack(3)], %{"@instance/1" => "template"})
    original = initial()
    {left, copy} = Catalog.instantiate(original, catalog, attack(3))
    {right, same_copy} = Catalog.instantiate(original, catalog, attack(7))
    assert copy == "@instance/2"
    assert same_copy == copy
    assert left.next_card_instance == 3
    assert left.rng == original.rng
    assert right.rng == original.rng
    assert original.card_instances == %{}
    assert Catalog.card!(catalog, "@instance/1") == attack(3)
    assert Catalog.card!(catalog, left, copy) == attack(3)
    assert Catalog.card!(catalog, right, copy) == attack(7)

    for {state, hp} <- [{left, 17}, {right, 13}] do
      state = State.put_zones(state, "p", Zones.new(hand: [copy]))
      {done, _} = CardPlay.play(state, catalog, "p", Action.play_card(copy, "e"))
      assert State.actor!(done, "e").hp == hp
      assert State.zones!(done, "p").discard == [copy]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    assert_raise ArgumentError, fn -> Catalog.put_instance(left, catalog, copy, attack(3)) end

    assert_raise ArgumentError, fn ->
      Catalog.put_instance(original, catalog, "@instance/1", attack(7))
    end

    shadow = %{original | card_instances: %{"@instance/1" => attack(7)}}
    assert_raise ArgumentError, fn -> Catalog.validate_instances!(shadow, catalog) end
    assert_raise ArgumentError, fn -> Catalog.card!(catalog, shadow, "@instance/1") end

    assert_raise ArgumentError, fn ->
      Catalog.validate_instances!(%{original | next_card_instance: 0})
    end
  end

  test "local Attack target choices preserve definitions through pending worker state and cleanup" do
    catalog = Catalog.new([], %{})
    {state, copy} = Catalog.instantiate(initial(), catalog, attack(3))
    state = State.put_zones(state, "p", Zones.new(hand: [copy]))

    state = %{
      state
      | actors: Map.put(state.actors, "second", Actor.new(:enemy, 20, 20)),
        enemy_layout: %{state.enemy_layout | rows: Map.put(state.enemy_layout.rows, "second", 1)}
    }

    {waiting, _} = Program.run(state, Autoplay.new("p", copy, :hand), catalog: catalog)
    assert Choices.available(waiting) == ["e", "second"]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "second")
    assert State.actor!(done, "e").hp == 20
    assert State.actor!(done, "second").hp == 17
    assert State.zones!(done, "p").discard == [copy]
    assert done.card_instances == state.card_instances
  end

  test "local mandatory draw callbacks and Scry autoplay use the same definitions as ordinary play" do
    catalog = Catalog.new([], %{})

    state =
      Catalog.put_instance(initial(), catalog, "void", Cards.VoidCard.base())
      |> State.put_zones("p", Zones.new(draw: ["void"], known_top: ["void"]))

    {drawn, _} =
      Program.run(state, Effect.draw("p", Quantity.literal(:count, 1)), catalog: catalog)

    assert State.actor!(drawn, "p").energy == 2
    assert State.zones!(drawn, "p").supply == ["void"]

    state =
      Catalog.put_instance(initial(), catalog, "weave", Cards.Weave.base())
      |> State.put_zones("p", Zones.new(draw: ["weave"]))

    {waiting, _} =
      Program.run(state, Scry.new("p", Quantity.literal(:count, 1)), catalog: catalog)

    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["weave"])
    assert State.actor!(done, "e").hp == 14
    assert State.zones!(done, "p").discard == ["weave"]
    assert State.zones!(done, "p").playing == []
  end

  test "filtered reads, intrinsic Ethereal, public combat definitions and worker combat include local cards" do
    catalog = Catalog.new([], %{})
    card = Cards.GhostlyArmor.base()

    state =
      Catalog.put_instance(initial(), catalog, "ghost", card)
      |> State.put_zones("p", Zones.new(hand: ["ghost"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    count = Quantity.card_count("p", :hand, CardFilter.kind(:skill))
    assert Quantity.evaluate(count, state, catalog) == 1
    rules = %{"e" => Program.sequence([])}
    combat = Combat.new(state, catalog, "p", ["e"], rules, phase: :play, turn: 1, hand_size: 1)
    assert Combat.observe(combat).cards["ghost"] == Card.mechanics(card)
    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
    {waiting, _} = Combat.step(combat, :end_turn)
    [{:reaction, id}] = Combat.legal_actions(waiting)
    {done, _} = Combat.step(waiting, {:reaction, id})
    assert State.zones!(done.state, "p").exhaust == ["ghost"]
    assert done.turn == 2
  end

  test "unknown local draw definitions and allocator state are omitted from previews" do
    catalog = Catalog.new([], %{})

    drawer =
      Card.new(
        "drawer",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
      )

    previews =
      for child <- [attack(3), Cards.Protect.base(), Cards.GhostlyArmor.base()] do
        state =
          initial()
          |> Catalog.put_instance(catalog, "parent", drawer)
          |> Catalog.put_instance(catalog, "child", child)
          |> State.put_zones("p", Zones.new(hand: ["parent"], draw: ["child"]))

        combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])})
        refute Map.has_key?(Combat.observe(combat).cards, "child")
        preview = CardPlay.preview(state, catalog, "p", Action.play_card("parent"))
        assert preview.status == :requires_chance
        refute Map.has_key?(preview.observation, :card_instances)
        refute Map.has_key?(preview.observation, :next_card_instance)
        preview
      end

    assert Enum.uniq(previews) |> length() == 1
  end
end
