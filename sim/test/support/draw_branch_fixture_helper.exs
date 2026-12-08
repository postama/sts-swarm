defmodule Spire.DrawBranchFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    PowerChange,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Powers.Dexterity

  def verify(definitions, name) do
    document =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for example <- document["cases"] do
      kind = String.to_existing_atom(example["kind"])
      drawn = Card.new("drawn", Quantity.literal(:energy, 0), kind, Program.sequence([]))
      key = example["key"]
      catalog = Catalog.new(definitions ++ [drawn], %{key => key, "drawn" => "drawn"})

      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, block: example["block"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones(
          "p",
          Zones.new(
            hand: [key],
            draw: if(example["zone"] == "draw", do: ["drawn"], else: []),
            discard: if(example["zone"] == "discard", do: ["drawn"], else: []),
            draw_blocked: example["blocked"]
          )
        )

      {state, _} =
        Program.run(
          state,
          PowerChange.new(
            :apply_power,
            "p",
            Dexterity.definition(),
            Quantity.literal(:count, example["dexterity"])
          )
        )

      action = Action.play_card(key)
      assert action in CardPlay.legal_actions(state, catalog, "p")
      {done, trace} = CardPlay.play(state, catalog, "p", action)
      expected = example["after"]
      assert State.actor!(done, "p").block == expected["block"]
      assert State.actor!(done, "p").energy == expected["energy"]
      assert State.zones!(done, "p").hand == expected["hand"]
      assert State.zones!(done, "p").draw == expected["draw"]
      assert State.zones!(done, "p").discard == expected["discard"]
      assert done.rng.state == expected["rng_state"]
      assert Codec.decode_state(Codec.encode_state(done)) == done
      preview = CardPlay.preview(state, catalog, "p", action)

      if example["blocked"] or example["zone"] == "empty" do
        assert preview == %{observation: State.observe(done), trace: trace}
      else
        assert preview.status == :requires_chance
      end
    end

    for card <- definitions do
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end

    length(document["cases"])
  end
end
