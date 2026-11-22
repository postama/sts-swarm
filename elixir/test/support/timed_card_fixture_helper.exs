defmodule Spire.TimedCardFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  def verify(module, name) do
    document =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for example <- document["cases"] do
      key = example["key"]

      catalog =
        Catalog.new(
          module.definitions() ++ [idle],
          Map.new(example["draw"], &{&1, "idle"}) |> Map.put(key, key)
        )

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: 6, miracles: example["miracles"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(hand: [key], draw: example["draw"]))

      {state, _} = Program.run(state, Effect.lose_hp("p", Quantity.literal(:hp, example["lost"])))
      initial = state
      {state, trace} = CardPlay.play(initial, catalog, "p", Action.play_card(key))

      assert CardPlay.preview(initial, catalog, "p", Action.play_card(key)) == %{
               observation: State.observe(state),
               trace: trace
             }

      check(state, example["initial"])

      Enum.reduce(example["checkpoints"], state, fn expected, current ->
        {current, _} = PowerChange.expire_before_turn_start(current, "p")
        actor = State.actor!(current, "p")

        current =
          State.put_actor(current, "p", %{actor | hp_lost_this_turn: 0})
          |> Reactions.record(Event.new(:turn_start, "p", Quantity.literal(:count, 1)))

        done = drain(current, catalog)
        check(done, expected)
        done
      end)
    end

    for card <- module.definitions(),
        do: assert(Codec.decode_card(Codec.encode_card(card)) == card)

    length(document["cases"])
  end

  defp drain(state, catalog) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        assert Codec.decode_state(Codec.encode_state(state)) == state
        {next, trace} = Reactions.resolve(state, id, catalog: catalog, combat: true)
        preview = Reactions.preview(state, id, catalog: catalog, combat: true)

        if Map.get(preview, :status) != :requires_chance,
          do: assert(preview == %{observation: State.observe(next), trace: trace})

        drain(next, catalog)
    end
  end

  defp check(state, expected) do
    actor = State.actor!(state, "p")
    assert actor.hp == expected["hp"]

    assert actor.hp_loss_cap_remaining ==
             if(expected["cap"] == :null, do: nil, else: expected["cap"])

    assert actor.hp_lost_this_turn == expected["hp_lost_this_turn"]
    assert actor.energy == expected["energy"]
    assert actor.miracles == expected["miracles"]

    for zone <- [:hand, :draw, :discard, :exhaust, :powers],
        do: assert(Map.fetch!(State.zones!(state, "p"), zone) == expected[Atom.to_string(zone)])

    assert length(state.reactions.one_shots) == expected["timed_instances"]
    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end
end
