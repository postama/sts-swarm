defmodule Spire.CardPlayRuleTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardCost,
    CardFilter,
    CardPlay,
    CardPlayRule,
    Catalog,
    Choices,
    ChooseEnemy,
    Codec,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/card_policies.json") |> File.read!() |> :json.decode()
  @kinds %{"attack" => :attack, "skill" => :skill, "power" => :power}

  defp policy("free_card"),
    do:
      Power.new("free-card", [],
        max_stacks: 1,
        duration: :end_turn,
        card_rules: [CardPlayRule.new(CardFilter.all([]), cost: :free, consume: 1)]
      )

  defp policy("free_attack"),
    do:
      Power.new("free-attack", [],
        max_stacks: 1,
        duration: :end_turn,
        card_rules: [CardPlayRule.new(CardFilter.kind(:attack), cost: :free, consume: 1)]
      )

  defp policy("corruption"),
    do:
      Power.new("skill-rule", [],
        max_stacks: 1,
        card_rules: [
          CardPlayRule.new(CardFilter.kind(:skill), cost: :free, destination: :exhaust)
        ]
      )

  defp initial(energy \\ 0, miracles \\ 0) do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: energy, miracles: miracles),
      "e0" => Actor.new(:enemy, 100, 100),
      "e1" => Actor.new(:enemy, 100, 100)
    })
    |> State.put_zones("p", Zones.new(hand: ["probe"]))
  end

  defp apply_policy(state, power),
    do:
      elem(
        PowerChange.resolve(
          state,
          PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 1))
        ),
        0
      )

  test "108 reference cases compare every fixed/X cost, typed filter, payment and cleanup outcome" do
    assert length(@fixtures["cases"]) == 108

    for ex <- @fixtures["cases"] do
      power = policy(ex["policy"])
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

      card = Card.new("probe", cost, Map.fetch!(@kinds, ex["kind"]), body)
      catalog = Catalog.new([card], %{"probe" => "probe"})
      state = initial(ex["energy"], ex["miracles"]) |> apply_policy(power)

      expected =
        Enum.map(
          ex["outcomes"],
          &Action.play_card("probe", nil, if(&1["x"] == :null, do: nil, else: &1["x"]))
        )

      assert CardPlay.legal_actions(state, catalog, "p") == expected

      for {action, outcome} <- Enum.zip(expected, ex["outcomes"]) do
        {done, trace} =
          CardPlay.play(Codec.decode_state(Codec.encode_state(state)), catalog, "p", action)

        p = State.actor!(done, "p")
        z = State.zones!(done, "p")
        result = outcome["after"]

        assert {p.energy, p.miracles, p.block} ==
                 {result["energy"], result["miracles"], result["block"]}

        assert {z.hand, z.discard, z.exhaust, z.powers} ==
                 {result["hand"], result["discard"], result["exhaust"], result["powers"]}

        stacks = get_in(done.powers, ["p", power.key, :stacks]) || 0
        assert stacks == result["stacks"]

        assert CardPlay.preview(state, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        assert Codec.decode_state(Codec.encode_state(done)) == done
      end

      rule = PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 1))
      assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
      assert Power.mechanics(%{power | key: "renamed"}) == Power.mechanics(power)
    end
  end

  test "an Attack consumes all matching one-use sources even when free or zero-cost" do
    card = Card.new("probe", Quantity.literal(:energy, 0), :attack, Program.sequence([]))
    catalog = Catalog.new([card], %{"probe" => "probe"})

    for free <- [false, true] do
      state =
        initial() |> apply_policy(policy("free_card")) |> apply_policy(policy("free_attack"))

      {done, _} =
        if free do
          Program.run(state, Autoplay.new("p", "probe", :hand), catalog: catalog, combat: true)
        else
          CardPlay.play(state, catalog, "p", Action.play_card("probe"))
        end

      assert done.powers == %{}
      assert State.zones!(done, "p").discard == ["probe"]
      assert State.actor!(done, "p").energy == 0
    end
  end

  test "manual and autoplay suspended choices keep the start-time Exhaust destination after Power removal" do
    card =
      Card.new(
        "probe",
        Quantity.literal(:energy, 3),
        :skill,
        ChooseEnemy.new(
          Target.relative(:self),
          :enemy,
          Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2))
        )
      )

    catalog = Catalog.new([card], %{"probe" => "probe"})
    power = policy("corruption")

    for free <- [false, true] do
      state = initial() |> apply_policy(power)

      {waiting, _} =
        if free do
          Program.run(state, Autoplay.new("p", "probe", :hand), catalog: catalog, combat: true)
        else
          CardPlay.play(state, catalog, "p", Action.play_card("probe"))
        end

      assert State.zones!(waiting, "p").playing == ["probe"]

      {removed, _} =
        PowerChange.resolve(
          waiting,
          PowerChange.new(:remove_power, "p", power, Quantity.literal(:count, 1))
        )

      {done, trace} =
        Choices.resolve(Codec.decode_state(Codec.encode_state(removed)), "e0", combat: true)

      assert State.zones!(done, "p").exhaust == ["probe"]
      assert State.zones!(done, "p").discard == []
      assert State.actor!(done, "p").block == 2

      assert Choices.preview(removed, "e0", combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Catalog.card!(catalog, "probe").destination == :discard
    end
  end

  test "strict exchange rejects invalid rule timing and fields; end-turn expiry removes unspent waivers" do
    power = policy("free_card")
    rule = PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 1))
    envelope = :json.decode(Codec.encode_rule(rule))

    invalid =
      put_in(
        envelope,
        ["payload", "power", "card_rules", Access.at(0), "consume_at"],
        "after_card"
      )

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(:json.encode(invalid) |> IO.iodata_to_binary())
    end

    assert_raise ArgumentError, fn -> CardPlayRule.new(CardFilter.all([]), consume: 1) end
    {expired, _} = PowerChange.expire_after_end_turn(apply_policy(initial(), power), "p")
    assert expired.powers == %{}
  end
end
