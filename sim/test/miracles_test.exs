defmodule Spire.MiraclesTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardCost,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Effect,
    Miracles,
    Program,
    Quantity,
    Resolver,
    State,
    Target,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/miracles.json") |> File.read!() |> :json.decode()

  defp state(energy, tokens, hand \\ []) do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: energy, miracles: tokens),
      "e" => Actor.new(:enemy, 40, 40)
    })
    |> State.put_zones("p", Zones.new(hand: hand))
  end

  defp compare(state, expected) do
    actor = State.actor!(state, "p")
    zones = State.zones!(state, "p")

    assert {actor.energy, actor.miracles, actor.block} ==
             {expected["energy"], expected["miracles"], expected["block"]}

    assert {zones.hand, zones.discard} == {expected["hand"], expected["discard"]}
    assert state.rng.state == expected["rng_state"]
  end

  test "48 resource gains cap both direct and card gains without awarding surplus Energy" do
    assert length(@fixtures["gains"]) == 48

    for ex <- @fixtures["gains"] do
      initial = state(ex["energy"], ex["tokens"], ["gain"])
      gain = Effect.gain_miracles("p", Quantity.literal(:count, ex["amount"]))
      {direct, trace} = Resolver.resolve(initial, gain)
      compare(direct, ex["direct"])
      assert trace.change == min(ex["amount"], 5 - ex["tokens"])
      assert Codec.decode_rule(Codec.encode_rule(gain)) == gain

      card =
        Card.new(
          "gain",
          Quantity.literal(:energy, 0),
          :skill,
          Miracles.card_gain(Target.relative(:self), Quantity.literal(:count, ex["amount"]))
        )

      catalog = Catalog.new([card], %{"gain" => "gain"})
      action = Action.play_card("gain")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      compare(done, ex["card"])

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Codec.decode_state(Codec.encode_state(done)) == done
      assert State.actor!(initial, "p").miracles == ex["tokens"]
    end
  end

  test "80 fixed/X affordability cases cover every payment up to eleven without overflowing Energy" do
    assert length(@fixtures["payments"]) == 80

    for ex <- @fixtures["payments"] do
      x = ex["cost"] == -1
      cost = if x, do: CardCost.x(), else: Quantity.literal(:energy, ex["cost"])

      body =
        if x,
          do:
            Effect.gain_block(
              Target.relative(:self),
              Quantity.as(:block, Quantity.played_card(:x_energy))
            ),
          else: Program.sequence([])

      card = Card.new("pay", cost, :skill, body)
      catalog = Catalog.new([card], %{"pay" => "pay"})
      initial = state(ex["energy"], ex["tokens"], ["pay"])

      actions =
        Enum.map(
          ex["outcomes"],
          &Action.play_card("pay", nil, if(&1["x"] == :null, do: nil, else: &1["x"]))
        )

      assert CardPlay.legal_actions(initial, catalog, "p") == actions

      for {action, expected} <- Enum.zip(actions, ex["outcomes"]) do
        {done, trace} = CardPlay.play(initial, catalog, "p", action)
        compare(done, expected["after"])
        payment = if x, do: action.x_energy, else: ex["cost"]

        spent_energy =
          Enum.filter(trace, &(&1.op == :spend_energy)) |> Enum.map(& &1.amount) |> Enum.sum()

        spent_tokens =
          Enum.filter(trace, &(&1.op == :spend_miracles)) |> Enum.map(& &1.amount) |> Enum.sum()

        assert spent_energy == min(payment, ex["energy"])
        assert spent_energy + spent_tokens == payment

        assert CardPlay.preview(initial, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }
      end
    end
  end

  test "nine explicit token-use cases agree with Python including Energy cap consumption" do
    for ex <- @fixtures["uses"] do
      initial = state(ex["energy"], ex["tokens"])
      initial = %{initial | die: %Die{initial: 3, face: 3, locked: true}}

      combat =
        Combat.new(initial, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1
        )

      assert :use_miracle in Combat.legal_actions(combat) == ex["legal"]
      assert Codec.decode_combat_action(Codec.encode_combat_action(:use_miracle)) == :use_miracle

      if ex["legal"] do
        {done, trace} = Combat.step(combat, :use_miracle)
        compare(done.state, ex["after"])

        assert Combat.preview(combat, :use_miracle) == %{
                 observation: Combat.observe(done),
                 trace: trace
               }

        assert Codec.decode_combat(Codec.encode_combat(done)) == done
      else
        assert_raise ArgumentError, fn -> Combat.step(combat, :use_miracle) end
      end
    end
  end

  test "autoplay does not spend tokens or convert surplus, and tokens persist across turn resets" do
    card =
      Card.new(
        "gain",
        Quantity.literal(:energy, 3),
        :skill,
        Miracles.card_gain(Target.relative(:self), Quantity.literal(:count, 3))
      )

    catalog = Catalog.new([card], %{"gain" => "gain"})
    initial = state(0, 5) |> State.put_zones("p", Zones.new(discard: ["gain"]))
    rule = Autoplay.new("p", "gain", :discard)
    {done, trace} = Program.run(initial, rule, combat: true, catalog: catalog)
    assert {State.actor!(done, "p").energy, State.actor!(done, "p").miracles} == {0, 5}

    assert Program.preview(initial, rule, combat: true, catalog: catalog) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert State.actor!(Spire.Reactions.reset_turn(done), "p").miracles == 5
  end

  test "tokens cannot pay arbitrary Energy loss; strict actors and codecs reject invalid storage" do
    initial = state(0, 5)

    assert_raise ArgumentError, fn ->
      Resolver.resolve(initial, Effect.spend_energy("p", Quantity.literal(:energy, 1)))
    end

    assert_raise ArgumentError, fn ->
      Resolver.resolve(initial, Effect.spend_miracles("p", Quantity.literal(:count, 6)))
    end

    assert_raise ArgumentError, fn -> Actor.new(:enemy, 10, 10, miracles: 1) end
    assert_raise ArgumentError, fn -> Actor.new(:player, 10, 10, miracles: 6) end

    assert_raise ArgumentError, fn ->
      Resolver.resolve(initial, Effect.gain_miracles("e", Quantity.literal(:count, 1)))
    end

    encoded = :json.decode(Codec.encode_state(initial))
    invalid = put_in(encoded, ["payload", "actors", "p", "miracles"], 6)

    assert_raise ArgumentError, fn ->
      Codec.decode_state(:json.encode(invalid) |> IO.iodata_to_binary())
    end

    assert Quantity.evaluate(Quantity.resource("p", :miracles), initial) == 5
    assert State.observe(initial).actors["p"].miracles == 5
  end
end
