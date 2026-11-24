defmodule Spire.StudyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  alias Spire.Content.BoardGame.Cards.Study
  @fixtures __DIR__ |> Path.join("fixtures/study_power.json") |> File.read!() |> :json.decode()

  test "108 source cases retain raw fixed-two results beside stack-scaled draw correction" do
    assert length(@fixtures["cases"]) == 108
    power = Powers.Study.definition()
    assert Powers.fetch!(power.key) == power

    for ex <- @fixtures["cases"] do
      cards =
        Enum.map(
          ex["draw"],
          &Card.new(&1, Quantity.literal(:energy, 0), :skill, Program.sequence([]))
        )

      catalog = Catalog.new(cards, Map.new(cards, &{&1.key, &1.key}))

      initial =
        State.new(
          %{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)},
          ex["seed"]
        )
        |> State.put_stance("p", String.to_existing_atom(ex["stance"]))
        |> State.put_zones("p", Zones.new(draw: ex["draw"], draw_blocked: ex["blocked"]))

      {powered, _} =
        PowerChange.resolve(
          initial,
          PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, ex["stacks"]))
        )

      queued = Reactions.record(powered, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
      assert length(Reactions.available(queued)) == if(ex["stance"] == "calm", do: 1, else: 0)

      done =
        case Reactions.available(queued) do
          [] ->
            queued

          [id] ->
            preview = Reactions.preview(queued, id, catalog: catalog)

            {next, trace} =
              Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id,
                catalog: catalog
              )

            if length(ex["draw"]) > 0 and not ex["blocked"] do
              assert preview.status == :requires_chance
            else
              assert preview == %{observation: State.observe(next), trace: trace}
            end

            next
        end

      # Python's fixed-two result remains in the fixture; native draws use captured stacks.
      count = if ex["stance"] == "calm" and not ex["blocked"], do: ex["stacks"], else: 0
      expected = Enum.take(Enum.reverse(ex["draw"]), count)
      assert State.zones!(done, "p").hand == expected

      assert State.zones!(done, "p").draw ==
               Enum.take(ex["draw"], length(ex["draw"]) - length(expected))

      assert done.powers["p"][power.key].stacks == ex["after"]["stacks"]
      assert done.rng.state == ex["after"]["rng_state"]
    end

    change = PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 2))
    assert Codec.decode_rule(Codec.encode_rule(change)) == change
    assert Spire.Power.mechanics(%{power | key: "unfamiliar"}) == Spire.Power.mechanics(power)
  end

  test "16 card plays verify costs, physical Power placement and immediate inactivity" do
    assert Spire.CatalogFixture.verify(Study, "study_card") == 16
    for c <- Study.definitions(), do: assert(Cards.fetch!(c.key) == c)
  end

  test "two physical Studies draw four after next turn's normal draw and die" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    draws = for i <- 1..8, do: "draw-#{i}"

    copies =
      Map.new(draws, &{&1, "idle"})
      |> Map.merge(%{"a" => "BGStudy", "b" => "BGStudy+", "calm" => "BGTranquility+"})

    catalog = Catalog.new(Cards.definitions() ++ [idle], copies)

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones(
        "p",
        Zones.new(hand: ["a", "b", "calm"], draw: draws, known_top: Enum.reverse(draws))
      )

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

    {combat, _} = Combat.start(combat)
    ordered = Enum.drop(draws, -1)

    state =
      State.put_zones(
        combat.state,
        "p",
        Zones.new(
          hand: ["a", "b", "calm", "draw-8"],
          draw: ordered,
          known_top: Enum.reverse(ordered)
        )
      )

    combat = %{combat | state: state}

    for action <- Combat.legal_actions(combat),
        match?({:reaction, _}, action),
        do: flunk("unexpected first-turn ability")

    {combat, _} = Combat.step(combat, {:play, Action.play_card("a")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("b")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("calm")})
    assert State.zones!(combat.state, "p").powers == ["a", "b"]
    assert combat.state.powers["p"]["BGStudyPower"].stacks == 4
    assert State.zones!(combat.state, "p").hand == ["draw-8"]
    {combat, _} = Combat.step(combat, :end_turn)
    {combat, _} = Combat.step(combat, {:discard, "draw-8"})
    assert combat.turn == 2
    assert State.zones!(combat.state, "p").hand == ["draw-7"]
    assert combat.state.die.face in 1..6
    [id] = Reactions.available(combat.state)
    {done, _} = Combat.step(combat, {:reaction, id})

    assert State.zones!(done.state, "p").hand == [
             "draw-7",
             "draw-6",
             "draw-5",
             "draw-4",
             "draw-3"
           ]

    assert State.zones!(done.state, "p").powers == ["a", "b"]
    assert done.state.powers["p"]["BGStudyPower"].stacks == 4
  end
end
