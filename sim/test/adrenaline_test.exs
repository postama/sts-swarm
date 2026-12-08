defmodule Spire.AdrenalineTest do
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
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Adrenaline
  defp idle, do: Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

  test "16 Python plays compare Energy, printed draws, reshuffles, restrictions and Exhaust" do
    assert Spire.CatalogFixture.verify(Adrenaline, "adrenaline") == 16
  end

  test "the Energy grant is visible before hidden draws and respects the cap without leaking RNG" do
    for {card, gain} <- [{Adrenaline.base(), 1}, {Adrenaline.upgraded(), 2}], energy <- [5, 6] do
      catalog =
        Catalog.new(Adrenaline.definitions() ++ [idle()], %{
          "copy" => card.key,
          "a" => "idle",
          "b" => "idle",
          "c" => "idle"
        })

      states =
        for {draw, seed} <- [{["a", "b", "c"], 0}, {["c", "a", "b"], 42}] do
          State.new(
            %{
              "p" => Actor.new(:player, 10, 10, energy: energy),
              "e" => Actor.new(:enemy, 20, 20)
            },
            seed
          )
          |> State.put_zones("p", Zones.new(hand: ["copy"], draw: draw))
        end

      previews = Enum.map(states, &CardPlay.preview(&1, catalog, "p", Action.play_card("copy")))
      assert length(Enum.uniq(previews)) == 1
      preview = hd(previews)
      assert preview.status == :requires_chance
      assert preview.observation.actors["p"].energy == min(6, energy + gain)
      assert preview.observation.zones["p"].playing == ["copy"]
      assert preview.observation.zones["p"].exhaust == []
      assert preview.blocked_effect.amount == %{op: :literal, unit: :count, value: 2}

      for state <- states do
        {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
        granted = Enum.find(trace, &(&1.op == :gain_energy))
        assert {granted.amount, granted.energy_change} == {gain, min(gain, 6 - energy)}
        assert length(State.zones!(done, "p").hand) == 2
        assert State.zones!(done, "p").exhaust == ["copy"]
      end
    end
  end

  test "printed draws finish before cleanup queues Feel No Pain and Dark Embrace" do
    for {card, gain} <- [{Adrenaline.base(), 1}, {Adrenaline.upgraded(), 2}] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle()], %{
          "feel" => "BGFeel No Pain",
          "dark" => "BGDark Embrace",
          "adrenaline" => card.key,
          "a" => "idle",
          "b" => "idle",
          "c" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["feel", "dark", "adrenaline"],
            draw: ["a", "b", "c"],
            known_top: ["c", "b", "a"]
          )
        )

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("feel"))
      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("adrenaline"))
      assert State.actor!(queued, "p").energy == gain
      assert State.actor!(queued, "p").block == 0
      assert State.zones!(queued, "p").hand == ["c", "b"]
      assert State.zones!(queued, "p").exhaust == ["adrenaline"]
      assert length(Reactions.available(queued)) == 2

      assert CardPlay.preview(state, catalog, "p", Action.play_card("adrenaline")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      queued = Codec.decode_state(Codec.encode_state(queued))
      block = Enum.find(queued.reactions.pending, &(&1.body.op == :gain_block))
      {blocked, _} = Reactions.resolve(queued, block.id)
      assert State.actor!(blocked, "p").block == 1
      assert State.zones!(blocked, "p").hand == ["c", "b"]
      [id] = Reactions.available(blocked)
      {done, _} = Reactions.resolve(blocked, id)
      assert State.zones!(done, "p").hand == ["c", "b", "a"]
      assert State.actor!(done, "p").energy == gain
      assert State.actor!(done, "p").block == 1
    end
  end
end
