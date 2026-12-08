defmodule Spire.BattleTranceTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    Effect,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.BattleTrance
  @fixtures __DIR__ |> Path.join("fixtures/battle_trance.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "48 Python plays verify draw-before-restriction, reshuffles, blocked inputs and later attempts" do
    assert length(@fixtures["cases"]) == 48

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(example["draw"] ++ example["discard"] ++ ["held"], &{&1, "idle"})
        |> Map.put(key, key)

      catalog = Catalog.new(BattleTrance.definitions() ++ [idle()], copies)

      initial =
        State.new(
          %{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)},
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key, "held"],
            draw: example["draw"],
            discard: example["discard"],
            draw_blocked: example["blocked"]
          )
        )

      {next, trace} = CardPlay.play(initial, catalog, "p", Action.play_card(key))
      result = example["after"]
      zones = State.zones!(next, "p")
      assert zones.hand == result["hand"]
      assert zones.draw == result["draw"]
      assert zones.discard == result["discard"]
      assert zones.draw_blocked == result["blocked"]
      assert State.actor!(next, "p").energy == result["energy"]
      assert next.rng.state == result["rng_state"]
      assert Codec.decode_state(Codec.encode_state(next)) == next
      assert example["later_attempt"] == result

      {attempt, draw_trace} =
        Resolver.resolve(next, Effect.draw("p", Quantity.literal(:count, 2)))

      assert attempt == next
      assert draw_trace.drawn == 0
      preview = CardPlay.preview(initial, catalog, "p", Action.play_card(key))

      if not example["blocked"] and example["draw"] ++ example["discard"] != [] do
        assert preview.status == :requires_chance
        refute preview.observation.zones["p"].draw_blocked
      else
        assert preview == %{observation: State.observe(next), trace: trace}
      end
    end

    for c <- BattleTrance.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "abilities triggered by printed draws resolve only after the restriction is installed" do
    for {key, count} <- [{"BGBattle Trance", 3}, {"BGBattle Trance+", 4}] do
      draw = ["a", "b", "c", "d", "e", "f"]

      catalog =
        Catalog.new(
          BattleTrance.definitions() ++ [idle()],
          Map.new(draw, &{&1, "idle"}) |> Map.put("copy", key)
        )

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
        |> State.put_zones(
          "p",
          Zones.new(hand: ["copy"], draw: draw, known_top: Enum.reverse(draw))
        )
        |> Reactions.register(
          "extra-draw",
          Trigger.new(:card_drawn, Effect.draw("p", Quantity.literal(:count, 1)), actor: "p")
        )

      {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert length(queued.reactions.pending) == count

      done =
        Enum.reduce(queued.reactions.pending, queued, fn pending, current ->
          {next, trace} = Reactions.resolve(current, pending.id)
          assert Enum.find(trace, &(&1.op == :draw)).drawn == 0
          next
        end)

      assert State.zones!(done, "p").hand == Enum.take(Enum.reverse(draw), count)
      assert done.rng == state.rng
    end
  end

  test "Warcry still topdecks a hand card while its printed and Dark Embrace draws are blocked" do
    draw = ["a", "b", "c", "d", "e", "f"]

    catalog =
      Catalog.new(
        Cards.definitions() ++ [idle()],
        Map.new(draw ++ ["old"], &{&1, "idle"})
        |> Map.merge(%{
          "dark" => "BGDark Embrace",
          "trance" => "BGBattle Trance",
          "warcry" => "BGWarcry"
        })
      )

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 2), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["dark", "trance", "warcry", "old"],
          draw: draw,
          known_top: Enum.reverse(draw)
        )
      )

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("trance"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("warcry"))
    assert ["old"] in Choices.available(waiting)
    {queued, trace} = Choices.resolve(waiting, ["old"])

    assert Choices.preview(waiting, ["old"]) == %{
             observation: State.observe(queued),
             trace: trace
           }

    [id] = Reactions.available(queued)
    {done, trace} = Reactions.resolve(queued, id)
    assert Enum.find(trace, &(&1.op == :draw)).drawn == 0
    assert State.zones!(done, "p").known_top == ["old", "c", "b", "a"]
    assert State.zones!(done, "p").hand == ["f", "e", "d"]
    assert done.rng == state.rng
  end

  test "real combat clears the restriction before the next turn's opening draw" do
    for key <- ["BGBattle Trance", "BGBattle Trance+"] do
      draw = ["a", "b", "c", "d", "e", "f"]

      catalog =
        Catalog.new(
          BattleTrance.definitions() ++ [idle()],
          Map.new(draw, &{&1, "idle"}) |> Map.put("copy", key)
        )

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
        |> State.put_zones(
          "p",
          Zones.new(hand: ["copy"], draw: draw, known_top: Enum.reverse(draw))
        )

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("copy")})
      assert State.zones!(combat.state, "p").draw_blocked
      # Setup shuffled the deck; verify the next real top, not its supplied order.
      next_card = List.last(State.zones!(combat.state, "p").draw)
      assert is_binary(next_card)
      {ending, _} = Combat.step(combat, :end_turn)

      next =
        Enum.reduce(State.zones!(ending.state, "p").hand, ending, fn copy, current ->
          {next, _} = Combat.step(current, {:discard, copy})
          next
        end)

      refute State.zones!(next.state, "p").draw_blocked
      assert State.zones!(next.state, "p").hand == [next_card]
      assert next.turn == 2
    end
  end
end
