defmodule Spire.FlexTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Flex
  @fixtures __DIR__ |> Path.join("fixtures/flex.json") |> File.read!() |> :json.decode()

  test "72 actual Python sequences compare cap-limited temporary Strength, attacks and expiration" do
    assert length(@fixtures["cases"]) == 72

    for example <- @fixtures["cases"] do
      copies = Enum.map(1..example["copies"], &("flex-" <> Integer.to_string(&1)))

      attacks =
        Enum.map(List.duplicate(:attack, example["attacks"]) |> Enum.with_index(), fn {_, i} ->
          "attack-" <> Integer.to_string(i)
        end)

      catalog =
        Catalog.new(
          Cards.definitions(),
          Map.merge(
            Map.new(copies, &{&1, example["key"]}),
            Map.new(attacks, &{&1, "BGTwin Strike"})
          )
        )

      initial =
        State.new(%{
          "p" =>
            Actor.new(:player, 10, 10, energy: example["attacks"], strength: example["strength"]),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: copies ++ attacks))

      state =
        Enum.reduce(copies ++ attacks, initial, fn copy, s ->
          action = Action.play_card(copy, if(copy in attacks, do: "e", else: nil))
          {next, trace} = CardPlay.play(s, catalog, "p", action)

          assert CardPlay.preview(s, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        end)

      {state, _} =
        Resolver.resolve(
          state,
          Effect.gain_strength("p", Quantity.literal(:strength, example["permanent"]))
        )

      before = example["before_expiration"]
      assert State.actor!(state, "p").strength == before["strength"]
      assert State.actor!(state, "e").hp == before["enemy_hp"]
      assert State.actor!(state, "p").energy == before["energy"]
      assert length(state.reactions.one_shots) == before["temporary"]
      zones = State.zones!(state, "p")
      assert Enum.map(zones.discard, &Catalog.card!(catalog, &1).key) == before["discard"]
      assert Enum.map(zones.exhaust, &Catalog.card!(catalog, &1).key) == before["exhaust"]

      queued =
        state
        |> Codec.encode_state()
        |> Codec.decode_state()
        |> Reactions.record(Event.new(:turn_end, "p", Quantity.literal(:count, 1)))

      done =
        Enum.reduce(Enum.reverse(Reactions.available(queued)), queued, fn id, s ->
          {next, _} = Reactions.resolve(s, id)
          next
        end)

      assert State.actor!(done, "p").strength == example["after_strength"]
      assert example["after_temporary"] == 0
      assert done.reactions.one_shots == []

      assert Reactions.available(
               Reactions.record(done, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
             ) == []
    end

    for c <- Flex.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "real combat expires only the gained point before the enemy and never again next turn" do
    catalog =
      Catalog.new(Cards.definitions(), %{"flex" => "BGFlex+", "attack" => "BGTwin Strike"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 7),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["flex", "attack"]))

    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
    {combat, _} = Combat.start(combat)
    {combat, _} = Combat.step(combat, {:play, Action.play_card("flex")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("attack", "e")})
    assert State.actor!(combat.state, "p").strength == 8
    assert State.actor!(combat.state, "e").hp == 82

    combat = %{
      combat
      | state:
          Reactions.register(
            combat.state,
            "enemy-boundary",
            Trigger.new(:enemy_turn_start, Program.sequence([]))
          )
    }

    {waiting, _} = Combat.step(combat, :end_turn)
    [id] = Reactions.available(waiting.state)
    {expired, _} = Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})
    assert State.actor!(expired.state, "p").strength == 7
    assert expired.state.reactions.one_shots == []
    [enemy] = Reactions.available(expired.state)

    assert Enum.find(expired.state.reactions.pending, &(&1.id == enemy)).trigger ==
             "enemy-boundary"

    {next_turn, _} = Combat.step(expired, {:reaction, enemy})
    {ended, _} = Combat.step(next_turn, :end_turn)

    ended =
      Enum.reduce(State.zones!(ended.state, "p").hand, ended, fn copy, current ->
        if {:discard, copy} in Combat.legal_actions(current) do
          {next, _} = Combat.step(current, {:discard, copy})
          next
        else
          current
        end
      end)

    assert State.actor!(ended.state, "p").strength == 7
    assert length(Reactions.available(ended.state)) == 1
  end
end
