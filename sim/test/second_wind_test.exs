defmodule Spire.SecondWindTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.SecondWind
  @fixtures __DIR__ |> Path.join("fixtures/second_wind.json") |> File.read!() |> :json.decode()
  @kinds %{
    "attack" => :attack,
    "skill" => :skill,
    "skill2" => :skill,
    "power" => :power,
    "status" => :status,
    "curse" => :curse
  }
  defp idle(key, kind),
    do: Card.new(key, Quantity.literal(:energy, 0), kind, Program.sequence([]))

  test "20 Python plays verify non-Attack membership, moved counts, Block cap and retained copies" do
    assert length(@fixtures["cases"]) == 20

    for example <- @fixtures["cases"] do
      key = example["key"]
      held_cards = Enum.map(example["held"], &idle(&1, Map.fetch!(@kinds, &1)))

      catalog =
        Catalog.new(
          SecondWind.definitions() ++ held_cards,
          Map.new([key | example["held"]], &{&1, &1})
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: example["block"]),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: [key | example["held"]], retained: example["held"])
        )

      action = Action.play_card(key)
      {next, trace} = CardPlay.play(initial, catalog, "p", action)
      after_case = example["after"]
      zones = State.zones!(next, "p")
      assert zones.hand == after_case["hand"]
      assert zones.discard == after_case["discard"]
      assert zones.exhaust == after_case["exhaust"]
      assert zones.retained == after_case["retained"]
      assert State.actor!(next, "p").block == after_case["block"]
      assert State.actor!(next, "p").energy == after_case["energy"]
      assert TurnStats.get(next, "p").cards_exhausted == length(zones.exhaust)
      assert TurnStats.get(next, "p").skills_played == 1

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(next),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(next)) == next
    end

    for c <- SecondWind.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "Exhaust-triggered draws cannot change the captured non-Attack count or sweep new cards" do
    for {key, block} <- [{"BGSecond Wind", 2}, {"BGSecond Wind+", 4}] do
      catalog =
        Catalog.new(
          Cards.definitions() ++
            [idle("attack", :attack), idle("status", :status), idle("draw-skill", :skill)],
          %{
            "dark" => "BGDark Embrace",
            "wind" => key,
            "sentinel" => "BGSentinel",
            "attack" => "attack",
            "status" => "status",
            "draw-a" => "draw-skill",
            "draw-b" => "draw-skill"
          }
        )

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["dark", "wind", "sentinel", "attack", "status"],
            retained: ["attack", "status"],
            draw: ["draw-a", "draw-b"],
            known_top: ["draw-b", "draw-a"]
          )
        )

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("wind"))
      assert State.zones!(queued, "p").hand == ["attack"]
      assert State.zones!(queued, "p").exhaust == ["sentinel", "status"]
      assert State.zones!(queued, "p").discard == ["wind"]
      assert State.actor!(queued, "p").block == block
      assert State.actor!(queued, "p").energy == 0
      assert length(Reactions.available(queued)) == 3
      energy = Enum.find(queued.reactions.pending, &(&1.body.op == :gain_energy))
      {state, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), energy.id)

      done =
        Enum.reduce(Reactions.available(state), state, fn id, s ->
          {next, _} = Reactions.resolve(s, id)
          next
        end)

      assert State.zones!(done, "p").hand == ["attack", "draw-b", "draw-a"]
      assert State.zones!(done, "p").retained == ["attack"]
      assert State.actor!(done, "p").block == block
      assert State.actor!(done, "p").energy == 2
      assert TurnStats.get(done, "p").cards_exhausted == 2
    end
  end
end
