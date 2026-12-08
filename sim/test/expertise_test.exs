defmodule Spire.ExpertiseTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Codec, Program, Quantity, State, Zones}
  alias Spire.Content.BoardGame.Cards.Expertise
  @fixtures __DIR__ |> Path.join("fixtures/expertise.json") |> File.read!() |> :json.decode()
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  defp initial(seed),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)},
        seed
      )

  test "160 Python plays verify hand deficits, thresholds, exhausted supply and RNG" do
    assert length(@fixtures["cases"]) == 160

    for example <- @fixtures["cases"] do
      key = example["key"]

      copies =
        Map.new(example["held"] ++ example["draw"] ++ example["discard"], &{&1, "idle"})
        |> Map.put(key, key)

      catalog = Catalog.new(Expertise.definitions() ++ [idle()], copies)

      state =
        initial(example["seed"])
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key | example["held"]],
            draw: example["draw"],
            discard: example["discard"],
            draw_blocked: example["blocked"],
            retained: example["held"]
          )
        )

      action = Action.play_card(key)
      {next, trace} = CardPlay.play(state, catalog, "p", action)
      after_case = example["after"]
      zones = State.zones!(next, "p")
      assert zones.hand == after_case["hand"]
      assert zones.draw == after_case["draw"]
      assert zones.discard == after_case["discard"]
      assert zones.retained == after_case["retained"]
      assert State.actor!(next, "p").energy == after_case["energy"]
      assert next.rng.state == after_case["rng_state"]
      assert Codec.decode_state(Codec.encode_state(next)) == next
      preview = CardPlay.preview(state, catalog, "p", action)
      target = if key == "BGExpertise", do: 6, else: 7

      if not example["blocked"] and length(example["held"]) < target and
           example["draw"] ++ example["discard"] != [] do
        assert preview.status == :requires_chance
        assert preview.observation.zones["p"].hand == example["held"]
        assert preview.observation.zones["p"].playing == [key]
      else
        assert preview == %{observation: State.observe(next), trace: trace}
      end
    end

    for c <- Expertise.definitions() do
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "partial knowledge resolves the visible prefix without revealing hidden identities or RNG" do
    held = ["held-a", "held-b", "held-c"]

    catalog =
      Catalog.new(
        Expertise.definitions() ++ [idle()],
        Map.new(held ++ ["a", "b", "x", "y"], &{&1, "idle"}) |> Map.put("copy", "BGExpertise")
      )

    states =
      for {hidden, seed} <- [{"x", 0}, {"y", 42}] do
        initial(seed)
        |> State.put_zones(
          "p",
          Zones.new(hand: ["copy" | held], draw: [hidden, "a", "b"], known_top: ["b", "a"])
        )
      end

    previews = Enum.map(states, &CardPlay.preview(&1, catalog, "p", Action.play_card("copy")))
    assert length(Enum.uniq(previews)) == 1
    preview = hd(previews)
    assert preview.status == :requires_chance
    assert preview.observation.zones["p"].hand == held ++ ["b", "a"]
    assert preview.blocked_effect.amount == %{op: :literal, unit: :count, value: 1}

    for state <- states do
      {next, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert length(State.zones!(next, "p").hand) == 6
    end
  end
end
