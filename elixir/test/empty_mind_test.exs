defmodule Spire.EmptyMindTest do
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
    Stance,
    StanceChange,
    State,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.EmptyMind
  @fixtures __DIR__ |> Path.join("fixtures/empty_mind.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "144 Python cases compare draw-before-exit, empty piles, draw restrictions and payment" do
    assert length(@fixtures["cases"]) == 144

    for example <- @fixtures["cases"] do
      catalog =
        Catalog.new(
          EmptyMind.definitions() ++ [idle()],
          %{example["key"] => example["key"], "a" => "idle", "b" => "idle", "c" => "idle"}
        )

      draw = if example["empty"], do: [], else: ["a", "b", "c"]

      initial =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"]),
            "e" => Actor.new(:enemy, 40, 40)
          },
          example["seed"]
        )
        |> State.put_stance("p", stance(example["stance"]))
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [example["key"]],
            draw: draw,
            known_top: Enum.reverse(draw),
            draw_blocked: example["blocked"]
          )
        )

      action = Action.play_card(example["key"])

      assert CardPlay.legal_actions(initial, catalog, "p") ==
               if(example["played"], do: [action], else: [])

      done =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)

          assert Enum.find_index(trace, &(&1.op == :draw)) <
                   Enum.find_index(trace, &(&1.op == :change_stance))

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        else
          assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
          initial
        end

      assert State.stance!(done, "p") == stance(example["after"]["stance"])
      assert State.actor!(done, "p").energy == example["after"]["energy"]

      assert TurnStats.get(done, "p").stance_changes ==
               if(example["after"]["changed"], do: 1, else: 0)

      for zone <- [:hand, :draw, :discard] do
        assert Map.fetch!(State.zones!(done, "p"), zone) == example["after"][Atom.to_string(zone)]
      end

      assert done.rng.state == example["after"]["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end

    for card <- EmptyMind.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "unknown draws stop previews before Neutral entry and before the Calm exit refund" do
    for {card, amount} <- [{EmptyMind.base(), 2}, {EmptyMind.upgraded(), 3}],
        stance <- [:calm, :wrath] do
      catalog =
        Catalog.new(
          EmptyMind.definitions() ++ [idle()],
          %{"copy" => card.key, "a" => "idle", "b" => "idle", "c" => "idle"}
        )

      states =
        for {draw, seed} <- [{["a", "b", "c"], 0}, {["c", "b", "a"], 42}] do
          State.new(
            %{"p" => Actor.new(:player, 10, 10, energy: 6), "e" => Actor.new(:enemy, 40, 40)},
            seed
          )
          |> State.put_stance("p", stance)
          |> State.put_zones("p", Zones.new(hand: ["copy"], draw: draw))
        end

      previews = Enum.map(states, &CardPlay.preview(&1, catalog, "p", Action.play_card("copy")))
      assert length(Enum.uniq(previews)) == 1
      preview = hd(previews)
      assert preview.status == :requires_chance
      assert preview.observation.actors["p"].energy == 5
      assert preview.observation.stances["p"] == Stance.mechanics(stance)
      assert preview.observation.zones["p"].playing == ["copy"]
      assert preview.observation.zones["p"].discard == []
      assert preview.blocked_effect.amount == %{op: :literal, unit: :count, value: amount}
      refute Enum.any?(preview.trace, &(&1.op in [:change_stance, :gain_energy]))

      for state <- states do
        {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
        assert State.stance!(done, "p") == :neutral
        assert State.actor!(done, "p").energy == if(stance == :calm, do: 6, else: 5)
        assert length(State.zones!(done, "p").hand) == amount
      end
    end
  end

  test "draw-triggered Calm entry waits for every printed draw and Neutral exit" do
    for {card, amount} <- [{EmptyMind.base(), 2}, {EmptyMind.upgraded(), 3}] do
      catalog =
        Catalog.new(
          EmptyMind.definitions() ++ [idle()],
          %{"copy" => card.key, "a" => "idle", "b" => "idle", "c" => "idle"}
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_stance("p", :wrath)
        |> State.put_zones(
          "p",
          Zones.new(hand: ["copy"], draw: ["a", "b", "c"], known_top: ["c", "b", "a"])
        )
        |> Reactions.register(
          "draw-calm",
          Trigger.new(:card_drawn, StanceChange.new("p", :calm), actor: "p")
        )

      {queued, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert State.zones!(queued, "p").hand == Enum.take(["c", "b", "a"], amount)
      assert State.zones!(queued, "p").discard == ["copy"]
      assert State.stance!(queued, "p") == :neutral
      assert State.actor!(queued, "p").energy == 0
      assert length(queued.reactions.pending) == amount
      done = drain(Codec.decode_state(Codec.encode_state(queued)), catalog)
      assert State.stance!(done, "p") == :calm
      assert State.actor!(done, "p").energy == 0
      assert TurnStats.get(done, "p").stance_changes == 2
      assert State.zones!(done, "p").hand == State.zones!(queued, "p").hand
    end
  end

  defp drain(state, catalog) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        {next, _} = Reactions.resolve(state, id, catalog: catalog)
        drain(next, catalog)
    end
  end
end
