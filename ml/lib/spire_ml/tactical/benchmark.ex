defmodule SpireML.Tactical.Benchmark do
  @moduledoc "Seeded tactical turn problems and paired Act I solo combat evaluation."

  alias Spire.{Actor, Catalog, Combat, Die, Program, Quantity, RNG, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias SpireML.Scenario
  alias SpireML.Tactical.Position

  @starter List.duplicate("BGStrike_R", 5) ++ List.duplicate("BGDefend_R", 4) ++ ["BGBash"]
  @encounters [
    "BoardGame:Jaw Worm (Easy)",
    "BGCultist",
    "BoardGame:2 Louse",
    "BoardGame:Jaw Worm (Medium)"
  ]
  @hard_encounters ["BoardGame:Gremlin Nob", "BoardGame:Lagavulin", "BoardGame:3 Sentries"]
  @drafted Enum.drop(@starter, 1) ++ ["BGIron Wave", "BGUppercut+", "BGShrug It Off"]
  @suites [:lethal, :tradeoff, :act_one]

  def suites, do: @suites

  def cases(suite, seeds, encounters \\ :original)

  def cases(suite, seeds, _) when suite in [:lethal, :tradeoff] do
    for seed <- seeds, variant <- [0, 1], do: tactical_case(suite, variant, seed)
  end

  def cases(:act_one, seeds, encounters) do
    for {encounter, cards} <- act_one_encounters(encounters),
        prepared = Scenario.prepare(act_one_recipe(encounter, cards)),
        seed <- seeds do
      {combat, rng} = Scenario.build(prepared, seed)

      %{
        suite: :act_one,
        variant: encounter,
        seed: seed,
        combat: combat,
        rng: rng,
        deck: deck(combat)
      }
    end
  end

  defp act_one_encounters(:original), do: Enum.map(@encounters, &{&1, @starter})

  defp act_one_encounters(:expanded),
    do: act_one_encounters(:original) ++ Enum.map(@hard_encounters, &{&1, @drafted})

  def evaluate(cases, policy, limit, workers \\ 1) do
    rows =
      if workers == 1 do
        Enum.map(cases, &play(&1, policy.(&1), limit))
      else
        cases
        |> Task.async_stream(&play(&1, policy.(&1), limit),
          max_concurrency: workers,
          timeout: :infinity
        )
        |> Enum.map(fn {:ok, row} -> row end)
      end

    rows
    |> Enum.group_by(& &1.suite)
    |> Map.new(fn {suite, group} ->
      variants =
        group
        |> Enum.group_by(& &1.variant)
        |> Map.new(fn {variant, subset} -> {variant, summarize(subset)} end)

      {suite, Map.put(summarize(group), :variants, variants)}
    end)
  end

  defp summarize(group) do
    count = length(group)

    %{
      cases: count,
      successes: Enum.count(group, & &1.success),
      wins: Enum.count(group, & &1.won),
      mean_hp: Enum.sum(Enum.map(group, & &1.hp)) / count,
      mean_loss: Enum.sum(Enum.map(group, & &1.hp_lost)) / count,
      mean_damage: Enum.sum(Enum.map(group, & &1.damage)) / count,
      truncated: Enum.count(group, & &1.truncated)
    }
  end

  def play(test_case, policy, limit) do
    %{combat: initial, rng: rng, suite: suite} = test_case
    {combat, truncated} = finish(initial, rng, policy, suite, initial.turn, limit)
    outcome = Position.outcome(combat)
    loss = Position.outcome(initial).hp - outcome.hp
    damage = enemy_hp(initial) - enemy_hp(combat)

    success =
      not truncated and
        case suite do
          :tradeoff -> loss <= test_case.max_loss and damage >= test_case.min_damage
          _ -> outcome.won
        end

    Map.merge(outcome, %{
      suite: suite,
      variant: test_case.variant,
      seed: test_case.seed,
      hp_lost: loss,
      damage: damage,
      success: success,
      truncated: truncated
    })
  end

  defp finish(combat, rng, policy, suite, start_turn, left) do
    cond do
      Position.terminal?(combat) or (suite != :act_one and combat.turn > start_turn) ->
        {combat, false}

      left == 0 or Position.observe(combat).actions == [] ->
        {combat, true}

      true ->
        {action, rng} = policy.(combat, rng)
        finish(Position.step(combat, action), rng, policy, suite, start_turn, left - 1)
    end
  end

  defp act_one_recipe(encounter, cards) do
    %{
      "mode" => "combat",
      "start" => "setup",
      "cards" => cards,
      "encounter" => encounter,
      "copies" => 1,
      "relics" => ["BoardGame:BurningBlood"]
    }
  end

  # The first lethal needs three attacks. The second needs Bash before the Strike.
  defp kit(:lethal, 0), do: {["BGStrike_R", "BGStrike_R", "BGStrike_R"], 3, 3, 0, 0}
  defp kit(:lethal, 1), do: {["BGBash", "BGStrike_R"], 3, 3, 0, 0}

  # Spend the remaining energy on defense or offense according to the visible threat.
  defp kit(:tradeoff, 0), do: {["BGStrike_R+", "BGStrike_R"], 7, 2, 1, 2}
  defp kit(:tradeoff, 1), do: {["BGStrike_R+", "BGStrike_R"], 7, 2, 0, 3}

  defp tactical_case(suite, variant, seed) do
    {attacks, hp, energy, threat, min_damage} = kit(suite, variant)
    {engine_seed, rng} = RNG.next53(RNG.new(seed))
    hand = attacks ++ ["BGDefend_R+"]
    draw = @starter
    cards = Enum.map(hand ++ draw, &Cards.fetch!/1)
    copies = Enum.with_index(cards, &{"copy/#{&2}", &1.key})
    {hand, draw} = copies |> Enum.map(&elem(&1, 0)) |> Enum.split(length(hand))
    {hand, rng} = RNG.shuffle(rng, hand)
    {draw, rng} = RNG.shuffle(rng, draw)
    catalog = Catalog.new(Enum.uniq_by(cards, & &1.key), Map.new(copies))

    {player_hp, threat} =
      if suite == :lethal, do: {2 + rem(seed, 4), 2 + rem(seed, 5)}, else: {8, threat}

    state =
      %{
        "player" => Actor.new(:player, player_hp, 12, energy: energy),
        "enemy" => Actor.new(:enemy, hp, hp)
      }
      |> State.new(engine_seed)
      |> State.put_zones("player", Zones.new(hand: hand, draw: draw))

    state = %{state | die: %Die{face: 1, initial: 1, locked: true}}

    body =
      if threat == 0 do
        Program.sequence([])
      else
        Program.hits("enemy", ["player"], [Quantity.literal(:damage, threat)])
      end

    combat =
      Combat.new(state, catalog, "player", ["enemy"], %{"enemy" => body}, phase: :play, turn: 1)

    %{
      suite: suite,
      variant: variant,
      seed: seed,
      combat: combat,
      rng: rng,
      deck: deck(combat),
      max_loss: 0,
      min_damage: min_damage
    }
  end

  defp deck(combat), do: combat.catalog.copies |> Map.keys() |> Enum.sort()

  defp enemy_hp(combat) do
    Enum.sum(for id <- combat.enemy_order, do: State.actor!(combat.state, id).hp)
  end
end
