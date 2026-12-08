defmodule Spire.ChooseOptionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    ChooseEnemy,
    ChooseOption,
    Choices,
    Codec,
    Combat,
    Die,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  def definitions do
    own = Target.relative(:self)

    [
      Card.new(
        "probe",
        Quantity.literal(:energy, 1),
        :skill,
        ChooseOption.new(own, [
          Effect.gain_block(own, Quantity.literal(:block, 2)),
          Effect.gain_energy(own, Quantity.literal(:energy, 2))
        ]),
        destination: :exhaust
      )
    ]
  end

  test "24 Python scenarios verify legal option indexes and final outcomes with explicit Block cap correction" do
    assert Spire.CardOptionFixture.verify(__MODULE__, "printed_options") == 24
  end

  test "nested target choices keep the parent in play; continuation and Exhaust precede deferred abilities" do
    own = Target.relative(:self)

    option =
      ChooseOption.new(own, [
        Program.sequence([
          Effect.gain_block(own, Quantity.literal(:block, 2)),
          ChooseEnemy.new(
            own,
            :enemy,
            Effect.damage(Target.relative(:chosen_enemy), Quantity.literal(:damage, 3))
          )
        ]),
        Effect.gain_energy(own, Quantity.literal(:energy, 4))
      ])

    card =
      Card.new(
        "nested",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([option, Effect.gain_energy(own, Quantity.literal(:energy, 1))]),
        destination: :exhaust
      )

    catalog = Catalog.new([card], %{"copy" => "nested"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e0" => Actor.new(:enemy, 100, 100),
        "e1" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))
      |> Reactions.register(
        "block",
        Trigger.new(:block_gained, Effect.gain_energy("p", Quantity.literal(:energy, 2)),
          actor: "p"
        )
      )

    state = %{state | die: %Die{initial: 3, face: 3, locked: true}}

    combat =
      Combat.new(
        state,
        catalog,
        "p",
        ["e0", "e1"],
        %{"e0" => Program.sequence([]), "e1" => Program.sequence([])},
        phase: :play,
        turn: 1
      )

    {waiting, _} = Combat.step(combat, {:play, Action.play_card("copy")})
    assert Combat.legal_actions(waiting) == [{:choose_option, 0}, {:choose_option, 1}]

    assert Codec.decode_combat_action(Codec.encode_combat_action({:choose_option, 0})) ==
             {:choose_option, 0}

    {targeting, _} =
      Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:choose_option, 0})

    assert Combat.legal_actions(targeting) == [{:choose_enemy, "e0"}, {:choose_enemy, "e1"}]
    assert State.zones!(targeting.state, "p").playing == ["copy"]
    assert State.actor!(targeting.state, "p").energy == 0
    assert Reactions.available(targeting.state) == []

    {queued, trace} =
      Combat.step(Codec.decode_combat(Codec.encode_combat(targeting)), {:choose_enemy, "e1"})

    assert State.actor!(queued.state, "p").energy == 1
    assert State.actor!(queued.state, "e1").hp == 97
    assert State.zones!(queued.state, "p").exhaust == ["copy"]
    assert TurnStats.get(queued.state, "p").cards_played == 1
    assert TurnStats.get(queued.state, "p").skills_played == 1
    assert TurnStats.get(queued.state, "p").attacks_played == 0

    assert Combat.preview(targeting, {:choose_enemy, "e1"}) == %{
             observation: Combat.observe(queued),
             trace: trace
           }

    [id] = Reactions.available(queued.state)
    {done, _} = Combat.step(queued, {:reaction, id})
    assert State.actor!(done.state, "p").energy == 3
  end

  test "only the selected branch reads hidden cards and malformed worker snapshots are rejected" do
    card =
      Card.new(
        "branch",
        Quantity.literal(:energy, 0),
        :skill,
        ChooseOption.new(Target.relative(:self), [
          Effect.draw(Target.relative(:self), Quantity.literal(:count, 1)),
          Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1))
        ])
      )

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card, idle], %{"copy" => "branch", "hidden" => "idle"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Zones.new(hand: ["copy"], draw: ["hidden"]))

    {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
    assert Choices.preview(waiting, 0).status == :requires_chance
    {safe, trace} = Choices.resolve(waiting, 1)
    assert Choices.preview(waiting, 1) == %{observation: State.observe(safe), trace: trace}
    assert State.zones!(safe, "p").draw == ["hidden"]
    assert_raise ArgumentError, fn -> Choices.resolve(waiting, 2) end
    invalid = %{waiting | pending_choice: %{waiting.pending_choice | candidates: [0, 3]}}
    assert_raise ArgumentError, fn -> Codec.decode_state(Codec.encode_state(invalid)) end
    assert_raise ArgumentError, fn -> apply(ChooseOption, :new, ["p", []]) end
  end
end
