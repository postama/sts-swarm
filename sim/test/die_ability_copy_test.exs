defmodule Spire.DieAbilityCopyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Choices,
    Codec,
    Die,
    DieAbilityCopy,
    Effect,
    Power,
    Program,
    Quantity,
    Relic
  }

  alias Spire.{State, Target}

  test "copy filters eligible faces and preserves the locked die and owned trigger budgets" do
    owner = Target.relative(:self)
    energy = Effect.gain_energy(owner, q(:energy, 2))
    block = Effect.gain_block(owner, q(:block, 2))

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> Relic.install(
        "p",
        Relic.new("energy", Power.new("energy", [Relic.die_trigger(owner, [2], energy)]))
      )
      |> Relic.install(
        "p",
        Relic.new("block", Power.new("block", [Relic.die_trigger(owner, [3], block)]))
      )

    state = %{state | die: %Die{initial: 4, face: 4, locked: true}}
    fallback = Program.sequence([])
    rule = DieAbilityCopy.new("p", [2], fallback)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    {next, _} = Program.run(state, rule)
    assert State.actor!(next, "p").energy == 2
    assert State.actor!(next, "p").block == 0
    assert next.die == state.die
    assert next.reactions.combat_uses == %{}
  end

  test "Loaded Die grants one Block on printed faces four and five" do
    for face <- 1..5 do
      state = ready(["BoardGame:BGTheDieRelic"], face)

      case Spire.Reactions.available(state) do
        [id] ->
          assert face in [4, 5]
          {done, _} = Spire.Reactions.resolve(state, id)
          assert State.actor!(done, "p").block == 1

        [] ->
          assert face in [1, 2, 3]
      end
    end
  end

  test "Loaded Die can trigger its own Block or a different face ability" do
    state = ready(["BoardGame:BGTheDieRelic", "BGSundial"], 6)
    [id] = Spire.Reactions.available(state)
    {next, _} = Spire.Reactions.resolve(state, id)

    assert Choices.available(next) == [0, 1]

    outcomes =
      for option <- [0, 1] do
        {result, _} = Choices.resolve(next, option)
        actor = State.actor!(result, "p")
        {actor.block, actor.energy}
      end

    assert Enum.sort(outcomes) == [{0, 2}, {1, 0}]
  end

  test "Dolly's Mirror can trigger a different face without changing the roll" do
    state = ready(["BGDollysMirror", "BGSundial"], 1)
    [id] = Spire.Reactions.available(state)
    {state, _} = Spire.Reactions.resolve(state, id)
    assert State.actor!(state, "p").energy == 2
    assert state.die.face == 1
  end

  test "Nilry's Codex excludes other faces and retains the owner's printed draw" do
    state = ready(["BGNilry's Codex", "BGSundial", "BGHappy Flower"], 4)

    copy =
      Enum.find_value(state.reactions.pending, fn pending ->
        if is_struct(pending.body, DieAbilityCopy), do: pending.id
      end)

    [flower] = Spire.Reactions.available(state) -- [copy]
    {state, _} = Spire.Reactions.resolve(state, copy)
    assert Choices.available(state) == [0, 1]
    assert flower in Spire.Reactions.available(%{state | pending_choice: nil})
  end

  test "Charon's Ashes deals damage only after paying its optional Exhaust" do
    state = ready(["BGCharonsAshes"], 2)
    state = State.put_zones(state, "p", Spire.Zones.new(hand: ["payment"]))
    card = Spire.Card.new("definition", q(:energy, 0), :skill, Program.sequence([]))
    catalog = Spire.Catalog.new([card], %{"payment" => "definition"})
    [id] = Spire.Reactions.available(state)
    {choice, _} = Spire.Reactions.resolve(state, id, catalog: catalog)

    {skipped, _} = Choices.resolve(choice, [], catalog: catalog)
    assert State.zones!(skipped, "p").exhaust == []
    assert skipped.pending_choice == nil

    {paid, _} = Choices.resolve(choice, ["payment"], catalog: catalog)
    assert State.zones!(paid, "p").exhaust == ["payment"]
    {resolved, _} = Choices.resolve(paid, "e", catalog: catalog)
    assert State.actor!(resolved, "e").hp == 8
  end

  defp ready(keys, face) do
    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> State.put_zones("p", Spire.Zones.new())

    state =
      Enum.reduce(keys, state, fn key, state ->
        Relic.install(state, "p", Spire.Content.BoardGame.Relics.fetch!(key))
      end)

    die = %Die{initial: face, face: face, locked: true}
    event = Spire.Event.new(:die_locked, "p", q(:die_face, face))
    Spire.Reactions.record(%{state | die: die}, event)
  end

  defp q(unit, value), do: Quantity.literal(unit, value)
end
