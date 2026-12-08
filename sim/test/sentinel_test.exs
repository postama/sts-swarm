defmodule Spire.SentinelTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardAbilities,
    CardMove,
    CardPlay,
    Catalog,
    Codec,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Sentinel
  @fixtures __DIR__ |> Path.join("fixtures/sentinel.json") |> File.read!() |> :json.decode()

  test "20 solo catalog cases agree with Python for play and Exhaust, including Energy cap" do
    for example <- @fixtures["cases"] do
      key = example["key"]
      card = Cards.fetch!(key)
      catalog = Catalog.new(Sentinel.definitions(), %{key => key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"], block: 4),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: [key]))
        |> CardAbilities.sync(catalog, "p")

      next =
        case {example["operation"], example["energy"]} do
          {"play", 0} ->
            assert CardPlay.legal_actions(state, catalog, "p") == []
            state

          {"play", _} ->
            {next, trace} = CardPlay.play(state, catalog, "p", Action.play_card(key))

            assert CardPlay.preview(state, catalog, "p", Action.play_card(key)) ==
                     %{observation: State.observe(next), trace: trace}

            assert next.reactions.pending == []
            next

          {"exhaust", _} ->
            {queued, _} = CardMove.resolve(state, CardMove.new("p", key, :hand, :exhaust))
            [id] = Reactions.available(queued)
            assert State.actor!(queued, "p").energy == example["energy"]
            {next, trace} = Reactions.resolve(queued, id)

            assert Reactions.preview(queued, id) == %{
                     observation: State.observe(next),
                     trace: trace
                   }

            next
        end

      assert State.actor!(next, "p").block == example["after_block"]
      assert State.actor!(next, "p").energy == example["after_energy"]
      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").discard == example["discard"]
      assert State.zones!(next, "p").exhaust == example["exhaust"]
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar-name"}) == Card.mechanics(card)
    end
  end
end
