defmodule Spire.RunCodecTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, Run, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.Cards
  alias Spire.RunMap.Room

  defp run(rooms, options) do
    strike = Cards.fetch!("BGStrike_R")
    catalog = Catalog.new([strike, strike.upgrade], %{"a" => strike.key})
    state = State.new(%{"p" => Actor.new(:player, 12, 12, gold: 6)})
    items = RunItems.new(state, "p", catalog, ["a"])

    rooms =
      Enum.with_index(rooms, fn kind, row ->
        %Room{key: Integer.to_string(row), row: row, kind: kind, token: row > 0}
      end)

    keys = Enum.map(rooms, & &1.key)
    map = RunMap.new(rooms, Enum.zip(keys, tl(keys)), hd(keys))
    Run.board_game(items, %{exordium: map, city: map}, :ironclad, options)
  end

  defp checkpoint(run) do
    json = Codec.encode_run(run)
    decoded = Codec.decode_run(json)
    assert decoded == run
    assert Codec.encode_run(decoded) == json
    assert Run.observe(decoded) == Run.observe(run)

    for action <- Run.legal_actions(run) do
      action = Codec.decode_run_action(Codec.encode_run_action(action))
      assert Run.step(decoded, action) == Run.step(run, action)
    end

    decoded
  end

  test "trusted run checkpoints resume an Event die, combat, and Merchant closing" do
    run =
      run([:event, :combat, :shop],
        seed: 7,
        neow: false,
        event_decks: %{exordium: ["BGWheel of Change", "BGLab"]},
        encounter_decks: %{exordium: %{combat: ["BGCultist", "BoardGame:Slime Trio"]}}
      )

    assert Codec.schema_version() == 1
    assert Codec.encode_run(run) =~ "BGLab"
    refute inspect(Run.observe(run)) =~ "BGLab"

    event = run |> checkpoint() |> Run.step({:enter_room, "0"}) |> Run.step({:event, "spin"})
    assert event.items.state.die.face
    checkpoint(event)

    combat =
      run
      |> Map.put(:position, "0")
      |> Map.put(:phase, :travel)
      |> Run.step({:enter_room, "1"})
      |> Run.step(:begin_combat)

    checkpoint(combat)

    shop =
      run
      |> Map.put(:position, "1")
      |> Map.put(:phase, :travel)
      |> Run.step({:enter_room, "2"})
      |> Run.step({:shop, :close_shop})

    checkpoint(shop)
  end

  test "legacy standard checkpoints still load and concealed-map checkpoints are rejected" do
    run = run([:combat], seed: 8)
    encoded = Codec.encode_run(run)
    document = :json.decode(encoded)
    refute Map.has_key?(document["payload"], "uncertain_future")

    legacy = put_in(document, ["payload", "uncertain_future"], false)
    assert legacy |> :json.encode() |> IO.iodata_to_binary() |> Codec.decode_run() == run

    legacy = put_in(legacy, ["payload", "uncertain_future"], true)

    assert_raise ArgumentError, "checkpoint uses a retired run mode", fn ->
      legacy |> :json.encode() |> IO.iodata_to_binary() |> Codec.decode_run()
    end
  end

  test "run checkpoints resume both stages of the Neow opening" do
    run = run([:combat], seed: 8)
    assert run.phase == :opening_start
    run = checkpoint(run)
    neow = Run.step(run, {:item, :skip_run_reward})
    assert neow.phase == :opening_choice
    checkpoint(neow)
  end
end
