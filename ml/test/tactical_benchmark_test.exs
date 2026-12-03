defmodule SpireML.TacticalBenchmarkTest do
  use ExUnit.Case, async: true

  alias Spire.{Card, ChooseCards, Combat, Effect, Program, Quantity, State}
  alias SpireML.Tactical.{Baseline, Benchmark, Position}

  test "each tactical objective is attainable and passing the turn misses it" do
    for suite <- [:lethal, :tradeoff], test_case <- Benchmark.cases(suite, 1..2) do
      fail = Benchmark.play(test_case, fn _, rng -> {:end_turn, rng} end, 1)
      refute fail.success

      solution =
        case {suite, test_case.variant} do
          {:lethal, 0} -> ["BGStrike_R", "BGStrike_R", "BGStrike_R"]
          {:lethal, 1} -> ["BGBash", "BGStrike_R"]
          {:tradeoff, 0} -> ["BGStrike_R+", "BGDefend_R+"]
          {:tradeoff, 1} -> ["BGStrike_R+", "BGStrike_R"]
        end

      policy = fn combat, remaining ->
        case remaining do
          [card | tail] ->
            action =
              Enum.find(Position.observe(combat).actions, fn
                {:play, action} -> combat.catalog.copies[action.copy] == card
                _ -> false
              end)

            assert action
            {action, tail}

          [] ->
            actions = Position.observe(combat).actions
            {Enum.find(actions, hd(actions), &(&1 == :end_turn)), []}
        end
      end

      assert Benchmark.play(%{test_case | rng: solution}, policy, 8).success
    end
  end

  test "baseline evaluation is paired and deterministic on all three suites" do
    cases = Enum.flat_map(Benchmark.suites(), &Benchmark.cases(&1, 1..2))

    for policy <- [&Baseline.random/2, &Baseline.greedy/2] do
      result = Benchmark.evaluate(cases, fn _ -> policy end, 100)
      assert result == Benchmark.evaluate(cases, fn _ -> policy end, 100)
      assert result.lethal.cases == 4
      assert result.tradeoff.cases == 4
      assert result.tradeoff.variants[0].cases == 2
      assert result.tradeoff.variants[1].cases == 2
      assert result.act_one.cases == 8
    end
  end

  test "expanded Act I includes elites with the drafted deck" do
    cases = Benchmark.cases(:act_one, 1..1, :expanded)
    assert length(cases) == 7

    sentries = Enum.find(cases, &(&1.variant == "BoardGame:3 Sentries"))
    assert length(sentries.combat.enemy_order) == 3
    assert "BGUppercut+" in Map.values(sentries.combat.catalog.copies)

    result = Benchmark.evaluate(cases, fn _ -> &Baseline.greedy/2 end, 120)
    assert result.act_one.cases == 7
    assert result.act_one.truncated == 0
  end

  test "public enemy-turn deltas reflect Block, passing, and idle intent" do
    [%{combat: attack}, %{combat: idle}] = Benchmark.cases(:tradeoff, 1..1)
    attack_previews = previews(attack)
    idle_previews = previews(idle)

    assert attack_previews["BGDefend_R+"].enemy_turn == losses(1, 0, 1)
    assert attack_previews["BGStrike_R+"].enemy_turn == losses(1, 1, 0)
    assert attack_previews.end_turn.enemy_turn == losses(1, 1, 0)

    for key <- ["BGDefend_R+", "BGStrike_R+", :end_turn] do
      assert idle_previews[key].enemy_turn == losses(0, 0, 0)
    end
  end

  test "Weak and immediate lethal can prevent incoming HP loss without Block" do
    [%{combat: combat}, _] = Benchmark.cases(:tradeoff, 1..1)
    weak = Effect.apply_weak("enemy", Quantity.literal(:weak, 1))
    card = Card.new("weak", Quantity.literal(:energy, 1), :skill, Program.sequence([weak]))
    {state, copy} = Spire.Catalog.instantiate(combat.state, combat.catalog, card)
    zones = State.zones!(state, combat.player)
    state = State.put_zones(state, combat.player, %{zones | hand: [copy | zones.hand]})

    assert previews(%{combat | state: state})["weak"].enemy_turn == losses(1, 0, 1)

    state = State.put_actor(combat.state, "enemy", %{combat.state.actors["enemy"] | hp: 2})
    assert previews(%{combat | state: state})["BGStrike_R+"].enemy_turn == losses(1, 0, 1)
  end

  test "enemy-turn deltas stay unknown when passing reaches hidden chance or another choice" do
    [%{combat: combat}, _] = Benchmark.cases(:tradeoff, 1..1)
    one = Quantity.literal(:count, 1)
    draw = Effect.draw(combat.player, one)
    choice = ChooseCards.new(combat.player, :discard, one, one, Program.sequence([]))

    for effect <- [draw, choice] do
      interrupted =
        Combat.new(
          combat.state,
          combat.catalog,
          combat.player,
          combat.enemy_order,
          %{"enemy" => Program.sequence([effect])},
          phase: :play,
          turn: 1
        )

      assert Position.pass_loss(interrupted) == nil
      frame_previews = previews(interrupted)
      assert frame_previews.end_turn.enemy_turn == losses(nil, nil, nil)
      assert frame_previews["BGDefend_R+"].enemy_turn == losses(nil, nil, nil)
    end
  end

  defp previews(combat) do
    frame = Position.frame(combat)

    Enum.zip(frame.actions, frame.previews)
    |> Map.new(fn
      {{:play, action}, preview} ->
        {Spire.Catalog.card!(combat.catalog, combat.state, action.copy).key, preview}

      {action, preview} ->
        {action, preview}
    end)
  end

  defp losses(incoming, after_loss, prevented) do
    %{incoming_hp_loss: incoming, after_hp_loss: after_loss, prevented_hp_loss: prevented}
  end
end
