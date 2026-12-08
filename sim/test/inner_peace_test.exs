defmodule Spire.InnerPeaceTest do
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

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.InnerPeace
  @fixtures __DIR__ |> Path.join("fixtures/inner_peace.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
  defp stance(name), do: Enum.find(Stance.values(), &(Atom.to_string(&1) == name))

  test "144 Python plays compare the Calm draw branch and other-stance entry with restrictions and empty piles" do
    assert length(@fixtures["cases"]) == 144

    for example <- @fixtures["cases"] do
      catalog =
        Catalog.new(
          InnerPeace.definitions() ++ [idle()],
          %{
            example["key"] => example["key"],
            "a" => "idle",
            "b" => "idle",
            "c" => "idle",
            "d" => "idle"
          }
        )

      draw = if example["empty"], do: [], else: ["a", "b", "c", "d"]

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
          assert Enum.any?(trace, &(&1.op == :draw)) == (example["stance"] == "calm")
          assert Enum.any?(trace, &(&1.op == :change_stance)) == (example["stance"] != "calm")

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

    for card <- InnerPeace.definitions() do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)

      assert Card.mechanics(card).body.condition == %{
               op: :stance_is,
               owner: %{binding: :self},
               stance: :calm
             }
    end
  end

  test "only the Calm branch requires chance for an unknown draw pile" do
    for {card, amount} <- [{InnerPeace.base(), 3}, {InnerPeace.upgraded(), 4}],
        stance <- Stance.values() do
      catalog =
        Catalog.new(
          InnerPeace.definitions() ++ [idle()],
          %{"copy" => card.key, "a" => "idle", "b" => "idle", "c" => "idle", "d" => "idle"}
        )

      states =
        for {draw, seed} <- [{["a", "b", "c", "d"], 0}, {["d", "c", "b", "a"], 42}] do
          State.new(
            %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 40, 40)},
            seed
          )
          |> State.put_stance("p", stance)
          |> State.put_zones("p", Zones.new(hand: ["copy"], draw: draw))
        end

      previews = Enum.map(states, &CardPlay.preview(&1, catalog, "p", Action.play_card("copy")))
      assert length(Enum.uniq(previews)) == 1
      preview = hd(previews)
      assert preview.observation.stances["p"] == Stance.mechanics(:calm)
      assert preview.observation.actors["p"].energy == 0

      if stance == :calm do
        assert preview.status == :requires_chance
        assert preview.observation.zones["p"].playing == ["copy"]
        assert preview.blocked_effect.amount == %{op: :literal, unit: :count, value: amount}
      else
        refute Map.has_key?(preview, :status)
        assert preview.observation.zones["p"].discard == ["copy"]
        assert preview.observation.zones["p"].hand == []

        for state <- states do
          {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
          assert preview == %{observation: State.observe(done), trace: trace}
          assert done.rng == state.rng
          assert State.zones!(done, "p").draw == State.zones!(state, "p").draw
        end
      end
    end
  end

  test "successive copies choose entry then draw; deferred Wrath reactions do not run a fallback Calm branch" do
    for {card, amount} <- [{InnerPeace.base(), 3}, {InnerPeace.upgraded(), 4}] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle()], %{
          "first" => card.key,
          "second" => card.key,
          "fist" => "BGEmptyFist",
          "a" => "idle",
          "b" => "idle",
          "c" => "idle",
          "d" => "idle"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_stance("p", :wrath)
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["first", "second", "fist"],
            draw: ["a", "b", "c", "d"],
            known_top: ["d", "c", "b", "a"]
          )
        )
        |> Reactions.register(
          "draw-wrath",
          Trigger.new(:card_drawn, StanceChange.new("p", :wrath), actor: "p")
        )

      {calm, _} = CardPlay.play(initial, catalog, "p", Action.play_card("first"))
      assert State.stance!(calm, "p") == :calm
      assert State.actor!(calm, "p").energy == 2
      assert State.zones!(calm, "p").hand == ["second", "fist"]
      assert Reactions.available(calm) == []
      {queued, _} = CardPlay.play(calm, catalog, "p", Action.play_card("second"))
      assert State.stance!(queued, "p") == :calm
      assert State.actor!(queued, "p").energy == 1
      assert State.zones!(queued, "p").hand == ["fist"] ++ Enum.take(["d", "c", "b", "a"], amount)
      assert length(queued.reactions.pending) == amount
      ready = drain(Codec.decode_state(Codec.encode_state(queued)), catalog)
      assert State.stance!(ready, "p") == :wrath
      assert State.actor!(ready, "p").energy == 3
      assert TurnStats.get(ready, "p").stance_changes == 2
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("fist", "e"))
      assert Enum.find(trace, &(&1.op == :hit)).amount == 3
      assert State.stance!(done, "p") == :neutral
      assert State.actor!(done, "p").energy == 2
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
