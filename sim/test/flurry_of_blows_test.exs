defmodule Spire.FlurryOfBlowsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Program,
    Reactions,
    Stance,
    StanceChange,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.FlurryOfBlows

  @fixtures __DIR__
            |> Path.join("fixtures/flurry_of_blows.json")
            |> File.read!()
            |> :json.decode()
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "384 Python plays compare conditional hit counts, modifiers, shields and free play" do
    assert length(@fixtures["cases"]) == 384

    for example <- @fixtures["cases"] do
      catalog = Catalog.new(FlurryOfBlows.definitions(), %{example["key"] => example["key"]})

      initial =
        State.new(
          %{
            "p" =>
              Actor.new(:player, 10, 10,
                energy: example["energy"],
                strength: example["strength"],
                weak: example["weak"]
              ),
            "e" =>
              Actor.new(:enemy, 100, 100,
                block: example["block"],
                vulnerable: example["vulnerable"]
              )
          },
          example["seed"]
        )
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones("p", Zones.new(hand: [example["key"]]))

      count = if example["changed"], do: 1, else: 0
      initial = %{initial | turn_stats: %{"p" => TurnStats.new(stance_changes: count)}}
      action = Action.play_card(example["key"], "e")
      assert CardPlay.legal_actions(initial, catalog, "p") == [action]
      {done, trace} = CardPlay.play(initial, catalog, "p", action)

      expected_hits =
        if example["changed"],
          do: if(example["key"] == "BGFlurryOfBlows+", do: 3, else: 2),
          else: 1

      assert Enum.count(trace, &(&1.op == :hit)) == expected_hits
      enemy = State.actor!(done, "e")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {example["after"]["hp"], example["after"]["block"], example["after"]["vulnerable"]}

      assert State.actor!(done, "p").weak == example["after"]["weak"]
      assert State.actor!(done, "p").energy == example["after"]["energy"]
      assert State.zones!(done, "p").hand == example["after"]["hand"]
      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert TurnStats.get(done, "p").stance_changes == count
      assert done.rng.state == example["after"]["rng_state"]

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- FlurryOfBlows.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
      assert Card.mechanics(card).body.count.unit == :count
    end
  end

  test "a hit-triggered Wrath entry cannot add hits to the first copy but enables the next copy" do
    for {card, hits} <- [{FlurryOfBlows.base(), 2}, {FlurryOfBlows.upgraded(), 3}] do
      catalog =
        Catalog.new(FlurryOfBlows.definitions(), %{"first" => card.key, "second" => card.key})

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["first", "second"]))
        |> Reactions.register(
          "wrath",
          Trigger.new(:hit_dealt, StanceChange.new("p", :wrath), actor: "p")
        )

      {queued, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("first", "e"))
      assert Enum.count(trace, &(&1.op == :hit)) == 1
      assert TurnStats.get(queued, "p").stance_changes == 0
      assert State.stance!(queued, "p") == :neutral
      ready = drain(Codec.decode_state(Codec.encode_state(queued)))
      assert TurnStats.get(ready, "p").stance_changes == 1
      {queued, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("second", "e"))

      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) ==
               List.duplicate(2, hits)

      done = drain(queued)
      assert TurnStats.get(done, "p").stance_changes == 1
      assert State.actor!(done, "e").hp == 99 - 2 * hits
    end
  end

  test "leaving and returning to Neutral enables bonus hits, then the next turn resets that history" do
    for {card, hits} <- [{FlurryOfBlows.base(), 2}, {FlurryOfBlows.upgraded(), 3}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "calm" => "BGTranquility+",
          "exit" => "BGEmptyFist",
          "first" => card.key,
          "next" => card.key,
          "warcry" => "BGWarcry"
        })

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["calm", "exit", "first", "next", "warcry"]))

      combat =
        Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("calm")})
      {combat, _} = Combat.step(combat, {:play, Action.play_card("exit", "e")})
      assert State.stance!(combat.state, "p") == :neutral
      assert TurnStats.get(combat.state, "p").stance_changes == 2
      {combat, trace} = Combat.step(combat, {:play, Action.play_card("first", "e")})
      assert Enum.count(trace, &(&1.op == :hit)) == hits
      {choosing, _} = Combat.step(combat, {:play, Action.play_card("warcry")})
      {combat, _} = Combat.step(choosing, {:choose_cards, ["next"]})
      assert State.zones!(combat.state, "p").known_top == ["next"]
      {ending, _} = Combat.step(combat, :end_turn)
      next = discard(ending)
      assert next.phase == :play
      assert State.zones!(next.state, "p").hand == ["next"]
      assert TurnStats.get(next.state, "p").stance_changes == 0

      {done, trace} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(next)),
          {:play, Action.play_card("next", "e")}
        )

      assert Enum.count(trace, &(&1.op == :hit)) == 1
      assert State.actor!(done.state, "e").hp == 97 - hits
    end
  end

  test "lethal groups never retarget remaining hits and consume Weak and Vulnerable once" do
    for card <- FlurryOfBlows.definitions(), another <- [false, true] do
      catalog = Catalog.new(FlurryOfBlows.definitions(), %{"copy" => card.key})

      actors = %{
        "p" => Actor.new(:player, 10, 10, weak: 1),
        "e" => Actor.new(:enemy, 1, 1, vulnerable: 1)
      }

      actors = if another, do: Map.put(actors, "other", Actor.new(:enemy, 40, 40)), else: actors
      initial = State.new(actors) |> State.put_zones("p", Zones.new(hand: ["copy"]))
      initial = %{initial | turn_stats: %{"p" => TurnStats.new(stance_changes: 1)}}
      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))
      assert Enum.count(trace, &(&1.op == :hit)) == 1
      assert State.actor!(done, "p").weak == 0
      assert State.actor!(done, "e").vulnerable == 0
      assert State.outcome(done) == if(another, do: :ongoing, else: :won)
      if another, do: assert(State.actor!(done, "other").hp == 40)
    end
  end

  defp drain(state) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id)
        drain(next)
    end
  end

  defp discard(combat) do
    case Enum.find(Combat.legal_actions(combat), &match?({:discard, _}, &1)) do
      nil ->
        combat

      action ->
        {next, _} = Combat.step(combat, action)
        discard(next)
    end
  end
end
