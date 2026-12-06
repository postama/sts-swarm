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

  test "the greedy baseline sums actor deltas in actor ID order before resolving ties" do
    delta = %{hp: 0, block: 0, vulnerable: 0, strength: 0, energy: 0}

    # Use enough actors to exercise hash-map enumeration. In ID order the three
    # nonzero contributions are 0.4, 1.0, and -1.4, which sum to exactly zero.
    actors =
      Map.new(0..33, fn id ->
        delta =
          case id do
            2 -> %{delta | vulnerable: 1}
            3 -> %{delta | hp: -1}
            4 -> %{delta | block: 4}
            _ -> delta
          end

        {id, %{delta: delta, alive: true}}
      end)

    frame = %{
      observation: %{player: 0},
      actions: [:end_turn, :play],
      previews: [
        %{end_turn: %{net_hp_loss_if_end_turn: 0}},
        %{actors: actors, known_cards_drawn_count: 0}
      ]
    }

    assert Baseline.greedy_action(frame) == :end_turn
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

  test "multi-character Act I pairs the four physical starters and three drafted elites" do
    cases = Benchmark.cases(:act_one, 101..104, :multi_character)
    assert length(cases) == 112

    starters = [
      "BoardGame:Easy Small Slimes",
      "BoardGame:Jaw Worm (Easy)",
      "BGCultist",
      "BoardGame:2 Louse"
    ]

    elites = ["BoardGame:Gremlin Nob", "BoardGame:Lagavulin", "BoardGame:3 Sentries"]

    loadouts = [
      ironclad: {10, 10, "BGUppercut+"},
      silent: {9, 12, "BGBladeDance"},
      defect: {9, 10, "BGColdSnap"},
      watcher: {9, 10, "BGProtect"}
    ]

    for {character, {max_hp, starter_size, drafted_card}} <- loadouts do
      own = Enum.filter(cases, &(&1.character == character))
      assert Enum.frequencies_by(own, & &1.variant) == Map.new(starters ++ elites, &{&1, 4})
      assert Enum.frequencies_by(own, & &1.seed) == Map.new(101..104, &{&1, 7})

      for %{combat: combat, variant: encounter} <- own do
        assert State.actor!(combat.state, combat.player).max_hp == max_hp
        cards = Map.values(combat.catalog.copies)

        if encounter in elites do
          assert length(cards) == starter_size + 2
          assert drafted_card in cards
        else
          assert length(cards) == starter_size
          refute drafted_card in cards
        end
      end
    end

    result = Benchmark.evaluate(cases, fn _ -> &Baseline.greedy/2 end, 120, 4).act_one

    for {character, {max_hp, _, _}} <- loadouts do
      summary = result.characters[character]
      assert summary.cases == 28
      assert summary.win_rate == summary.wins / 28
      assert_in_delta summary.mean_hp_fraction, summary.mean_hp / max_hp, 1.0e-10
    end

    assert result.wins == Enum.sum(for {_, summary} <- result.characters, do: summary.wins)

    assert_in_delta result.mean_hp_fraction,
                    Enum.sum(for {_, summary} <- result.characters, do: summary.mean_hp_fraction) /
                      4,
                    1.0e-10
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
