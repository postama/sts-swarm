defmodule Spire.DevaFormTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Catalog,
    Codec,
    Combat,
    Die,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  @fixtures __DIR__
            |> Path.join("fixtures/deva_form_power.json")
            |> File.read!()
            |> :json.decode()

  test "16 card plays and 54 repeated token callback cases match Python" do
    assert Spire.CatalogFixture.verify(Cards.DevaForm, "deva_form_card") == 16
    assert length(@fixtures["cases"]) == 54

    for example <- @fixtures["cases"] do
      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10, energy: example["energy"], miracles: example["miracles"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new())

      {ready, _} =
        Program.run(
          initial,
          PowerChange.new(
            :apply_power,
            "p",
            Powers.DevaForm.definition(),
            Quantity.literal(:count, example["stacks"])
          )
        )

      Enum.reduce(example["checkpoints"], ready, fn expected, current ->
        queued =
          Reactions.record(current, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))

        [id] = Reactions.available(queued)
        {next, trace} = Reactions.resolve(queued, id)

        assert {State.actor!(next, "p").miracles, State.actor!(next, "p").energy} ==
                 {expected["miracles"], expected["energy"]}

        assert next.rng.state == expected["rng_state"]
        assert Reactions.preview_transition(queued, id) == {next, trace}
        assert Codec.decode_state(Codec.encode_state(next)) == next
        Reactions.reset_turn(next)
      end)
    end

    assert Powers.fetch!("BGDevaFormPower") == Powers.DevaForm.definition()
    for card <- Cards.DevaForm.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "two physical copies grant three Miracles after draw and die lock on later turns" do
    catalog = Catalog.new(Cards.definitions(), %{"base" => "BGDevaForm", "up" => "BGDevaForm+"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 4),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["base", "up"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {one, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {ready, _} = Combat.step(one, {:play, Action.play_card("up")})
    assert State.actor!(ready.state, "p").miracles == 0
    assert State.actor!(ready.state, "p").energy == 0
    assert ready.state.powers["p"]["BGDevaFormPower"].stacks == 3

    Enum.reduce([3, 5, 5], ready, fn tokens, current ->
      before = State.actor!(current.state, "p").miracles
      {queued, _} = Combat.step(current, :end_turn)
      assert queued.state.die.locked
      assert State.actor!(queued.state, "p").miracles == before
      [id] = Reactions.available(queued.state)
      {next, trace} = Combat.step(queued, {:reaction, id})

      assert Combat.preview(queued, {:reaction, id}) == %{
               observation: Combat.observe(next),
               trace: trace
             }

      assert next.phase == :play
      assert State.actor!(next.state, "p").miracles == tokens
      assert State.actor!(next.state, "p").energy == 3
      assert State.zones!(next.state, "p").powers == ["base", "up"]
      assert Codec.decode_combat(Codec.encode_combat(next)) == next
      next
    end)
  end
end
