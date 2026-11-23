defmodule Spire.CardReplayTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardCost,
    CardFilter,
    CardPlay,
    CardPlayRule,
    Catalog,
    Choices,
    Codec,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  @fixtures __DIR__ |> Path.join("fixtures/replay_grants.json") |> File.read!() |> :json.decode()

  defp grant(kind, copies, key) do
    Power.new(key, [],
      duration: :end_turn,
      card_rules: [CardPlayRule.new(CardFilter.kind(kind), copies: copies, consume: 1)]
    )
  end

  defp apply_grant(state, power, n \\ 1) do
    elem(
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, n))
      ),
      0
    )
  end

  defp initial(zones, hp \\ 100) do
    State.new(%{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, hp, hp)})
    |> State.put_zones("p", zones)
  end

  defp attack do
    body =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 3)
      ])

    Card.new("probe", Quantity.literal(:energy, 1), :attack, body, target: :enemy)
  end

  test "288 actual source plays verify eligibility, one reserved grant, triple precedence and resources" do
    assert length(@fixtures["cases"]) == 288

    for ex <- @fixtures["cases"] do
      kind = if ex["kind"] == "attack", do: :attack, else: :skill

      card =
        if kind == :attack,
          do: attack(),
          else:
            Card.new(
              "probe",
              Quantity.literal(:energy, 1),
              :skill,
              Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 2))
            )

      card = %{card | copyable: ex["copyable"], replayable: ex["replayable"]}
      catalog = Catalog.new([card], %{"probe" => "probe"})
      state = initial(Zones.new(hand: ["probe"]))
      state = State.put_actor(state, "p", %{State.actor!(state, "p") | block: ex["block"]})
      policies = [{"double", :attack, 1}, {"triple", :attack, 2}, {"skill", :skill, 1}]

      state =
        Enum.reduce(policies, state, fn {key, type, n}, state ->
          if ex[key] > 0, do: apply_grant(state, grant(type, n, key), ex[key]), else: state
        end)

      action = Action.play_card("probe", if(kind == :attack, do: "e", else: nil))

      {done, trace} =
        CardPlay.play(Codec.decode_state(Codec.encode_state(state)), catalog, "p", action)

      expected = ex["after"]
      assert State.actor!(done, "e").hp == expected["hp"]
      assert State.actor!(done, "p").block == expected["block"]
      assert State.actor!(done, "p").energy == expected["energy"]
      assert State.zones!(done, "p").discard == expected["discard"]
      assert State.zones!(done, "p").playing == []
      assert done.card_copies == %{}
      assert TurnStats.get(done, "p").cards_played == expected["cards_played"]
      assert TurnStats.get(done, "p").attacks_played == expected["attacks_played"]

      for {key, _, _} <- policies,
          do: assert((get_in(done.powers, ["p", key, :stacks]) || 0) == expected[key])

      assert CardPlay.preview(state, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "copy completes before original, and original retargets after its selected enemy dies" do
    catalog = Catalog.new([attack()], %{"probe" => "probe"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "e" => Actor.new(:enemy, 2, 2),
        "other" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", Zones.new(hand: ["probe"]))
      |> apply_grant(grant(:attack, 1, "double"))

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("probe", "e"))
    assert Choices.available(waiting) == ["e", "other"]
    assert State.zones!(waiting, "p").playing == ["probe"]
    refute Map.has_key?(waiting.powers, "p")

    {done, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e", combat: true)

    assert State.actor!(done, "e").hp == 0
    assert State.actor!(done, "other").hp == 17
    assert State.zones!(done, "p").discard == ["probe"]

    assert Enum.find_index(trace, &(&1.op == :copy_finished)) <
             Enum.find_index(trace, &(&1.op == :original_resumed))
  end

  test "copy's card reactions resolve before original with worker continuation and physical original aside" do
    catalog = Catalog.new([attack()], %{"probe" => "probe"})

    state =
      initial(Zones.new(hand: ["probe"]))
      |> apply_grant(grant(:attack, 1, "double"))
      |> apply_grant(Powers.Envenom.definition())

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("probe", "e"))
    assert State.actor!(waiting, "e").hp == 97
    assert State.zones!(waiting, "p").playing == ["probe"]
    assert State.zones!(waiting, "p").discard == []
    assert waiting.card_copies == %{}
    [id] = Reactions.available(waiting)

    {done, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(waiting)), id, catalog: catalog)

    assert Spire.Poison.count(done, "e") == 1
    assert State.actor!(done, "e").hp == 94
    assert State.zones!(done, "p").discard == ["probe"]
    assert TurnStats.get(done, "p").cards_played == 2
  end

  test "X copies inherit payment, and autoplay uses the same grants without paying" do
    body =
      Effect.gain_card_block(
        Target.relative(:self),
        Quantity.as(:block, Quantity.played_card(:x_energy))
      )

    card = Card.new("x", CardCost.x(), :skill, body)
    catalog = Catalog.new([card], %{"probe" => card.key})

    for free <- [false, true] do
      state = initial(Zones.new(hand: ["probe"])) |> apply_grant(grant(:skill, 1, "skill"))

      {done, _} =
        if free,
          do: Program.run(state, Autoplay.new("p", "probe", :hand), catalog: catalog),
          else: CardPlay.play(state, catalog, "p", Action.play_card("probe", nil, 3))

      assert State.actor!(done, "p").block == if(free, do: 0, else: 6)
      assert State.actor!(done, "p").energy == if(free, do: 3, else: 0)
      assert TurnStats.get(done, "p").cards_played == 2
      assert State.zones!(done, "p").discard == ["probe"]
    end
  end

  test "nested Scry choices preserve both copy and original continuations" do
    card = Cards.ThirdEye.base()
    tail = Card.new("tail", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card, tail], %{"probe" => card.key, "tail" => tail.key})

    state =
      initial(Zones.new(hand: ["probe"], draw: ["tail"]))
      |> apply_grant(grant(:skill, 1, "skill"))

    {first, _} = CardPlay.play(state, catalog, "p", Action.play_card("probe"))
    assert State.actor!(first, "p").block == 2
    assert map_size(first.card_copies) == 1
    {second, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(first)), [])
    assert State.actor!(second, "p").block == 4
    assert second.card_copies == %{}
    assert State.zones!(second, "p").playing == ["probe"]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(second)), [])
    assert State.zones!(done, "p").discard == ["probe"]
    assert TurnStats.get(done, "p").skills_played == 2
  end
end
