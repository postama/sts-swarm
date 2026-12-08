defmodule Spire.TimeWarpTest do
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
    Die,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.TimeWarp
  alias Spire.Content.BoardGame.Cards.{ThirdEye, Weave}
  @fixtures __DIR__ |> Path.join("fixtures/time_warp.json") |> File.read!() |> :json.decode()
  defp change(n),
    do: PowerChange.new(:apply_power, "p", TimeWarp.definition(), Quantity.literal(:count, n))

  defp idle,
    do:
      Card.new(
        "idle",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1)),
        retain: true
      )

  defp state(zones, seed \\ 42),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 100, 100)},
        seed
      )
      |> State.put_zones("p", zones)

  defp remaining(state), do: state.powers["p"]["BGTimeWarpPower"].stacks

  test "24 actual Time Warp sequences compare 144 play attempts, reapplication and the zero gate" do
    power = TimeWarp.definition()
    assert Powers.fetch!(power.key) == power
    assert Spire.PowerRestriction.budget?(power.restriction)
    assert power.stacking == :replace
    assert power.duration == :combat
    assert Power.mechanics(%{power | key: "renamed"}) == Power.mechanics(power)
    catalog = Catalog.new([idle()], Map.new(0..5, &{"c#{&1}", "idle"}))

    for example <- @fixtures["cases"] do
      {initial, _} =
        Program.run(
          state(Zones.new(hand: Enum.map(0..5, &"c#{&1}")), example["seed"]),
          change(example["initial"])
        )

      example["steps"]
      |> Enum.with_index()
      |> Enum.reduce(initial, fn {step, i}, current ->
        current =
          if i == 2 and example["reapply"] != :null do
            {next, _} = Program.run(current, change(example["reapply"]))
            next
          else
            current
          end

        assert Enum.map(CardPlay.legal_actions(current, catalog, "p"), & &1.copy) ==
                 step["before"]["legal"]

        next =
          if step["played"] do
            {done, _} =
              CardPlay.play(
                current,
                catalog,
                "p",
                Action.play_card(hd(State.zones!(current, "p").hand))
              )

            done
          else
            current
          end

        expected = step["after"]
        assert remaining(next) == expected["remaining"]
        assert State.actor!(next, "p").block == expected["block"]
        assert State.actor!(next, "p").energy == expected["energy"]
        assert State.zones!(next, "p").hand == expected["hand"]
        assert State.zones!(next, "p").discard == expected["discard"]
        assert TurnStats.get(next, "p").cards_played == expected["cards"]
        assert next.rng.state == expected["rng_state"]
        assert Codec.decode_state(Codec.encode_state(next)) == next
        next
      end)
    end
  end

  test "the source Weave cases spend Third Eye first, then allow or suppress its forced play" do
    catalog =
      Catalog.new(ThirdEye.definitions() ++ Weave.definitions(), %{
        "eye" => "BGThirdEye",
        "w" => "BGWeave"
      })

    for allowance <- [1, 2] do
      {initial, _} = Program.run(state(Zones.new(hand: ["eye"], draw: ["w"])), change(allowance))
      {looking, _} = CardPlay.play(initial, catalog, "p", Action.play_card("eye"))
      assert remaining(looking) == allowance - 1

      {done, trace} =
        Choices.resolve(Codec.decode_state(Codec.encode_state(looking)), ["w"], combat: true)

      assert Choices.preview(looking, ["w"], combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert remaining(done) == 0
      assert State.actor!(done, "e").hp == if(allowance == 1, do: 100, else: 94)
      assert TurnStats.get(done, "p").cards_played == allowance
      assert State.zones!(done, "p").discard == ["w", "eye"]
    end
  end

  test "zero persists until an explicit enemy allowance refresh; turn reset itself does not refill it" do
    catalog = Catalog.new([idle()], %{"a" => "idle", "b" => "idle"})
    {initial, _} = Program.run(state(Zones.new(hand: ["a", "b"])), change(1))
    initial = %{initial | die: %Die{initial: 4, face: 4, locked: true}}

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([change(3)])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {spent, _} = Combat.step(combat, {:play, Action.play_card("a")})
    assert remaining(spent.state) == 0
    assert Combat.legal_actions(spent) == [:end_turn]
    preview = Combat.preview(spent, :end_turn)
    assert preview.status == :requires_chance
    assert preview.observation.state.powers["p"]["BGTimeWarpPower"].stacks == 3
    {next, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(spent)), :end_turn)
    assert next.turn == 2
    assert remaining(next.state) == 3
    assert State.zones!(next.state, "p").hand == ["b", "a"]
    assert {:play, Action.play_card("b")} in Combat.legal_actions(next)
    assert Enum.any?(trace, &match?(%{op: :apply_power, before_stacks: 0, after_stacks: 3}, &1))
    assert Codec.decode_combat(Codec.encode_combat(next)) == next
  end
end
