defmodule Spire.CatalogMetadataTest do
  use ExUnit.Case, async: true
  alias Spire.{Card, CardCost, Codec, Quantity}
  alias Spire.Content.BoardGame.Cards

  @printed_cost_overrides %{
    "BGSadistic Nature" => 0,
    "BGSadistic Nature+" => 0
  }

  for {file, count} <- [
        {"character_card_metadata", 8},
        {"colorless_card_metadata", 10},
        {"status_option_metadata", 10}
      ] do
    @file_name file
    @case_count count
    test "source metadata matches #{file}" do
      data =
        __DIR__
        |> Path.join("fixtures/" <> @file_name <> ".json")
        |> File.read!()
        |> :json.decode()

      assert length(data["cases"]) == @case_count

      for ex <- data["cases"] do
        card = Cards.fetch!(ex["key"])
        assert Atom.to_string(card.rarity) == ex["rarity"]
        assert Atom.to_string(card.kind) == ex["kind"]

        expected_cost = Map.get(@printed_cost_overrides, ex["key"], ex["cost"])

        assert card.printed_cost ==
                 if(expected_cost == -1,
                   do: CardCost.x(),
                   else: Quantity.literal(:energy, expected_cost)
                 )

        for flag <- [:purgeable, :copyable, :replayable, :copyable_by_history],
            do: assert(Map.fetch!(card, flag) == ex[Atom.to_string(flag)])

        assert Codec.decode_card(Codec.encode_card(card)) == card
        assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
      end
    end
  end
end
