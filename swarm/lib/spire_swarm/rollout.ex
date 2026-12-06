defmodule SpireSwarm.Rollout do
  @moduledoc "Deterministic solo board-game workloads shared by native and browser workers."

  alias Spire.{Actor, Catalog, Combat, Encounter, RNG, Run, RunItems, State, Zones}
  alias Spire.Content.BoardGame.{Cards, Encounters, Maps, Relics}

  @player "player"
  @characters {:ironclad, :silent, :defect, :watcher}
  @draft [
    "BGInflame+",
    "BGDemon Form+",
    "BGTwin Strike+",
    "BGTwin Strike+",
    "BGUppercut+",
    "BGUppercut+",
    "BGWhirlwind+",
    "BGImpervious+",
    "BGShrug It Off+",
    "BGShrug It Off+"
  ]
  @encounters {"BGCultist", "BoardGame:Jaw Worm (Easy)", "BoardGame:2 Louse"}
  @relics ["BoardGame:BurningBlood", "BoardGame:BGTheDieRelic"]
  @acts %{exordium: 1, city: 2, beyond: 3}
  @decision_limit 4_000

  @doc """
  Runs consecutive seeds in ascending order. The digest is SHA-256 over an ETF
  v1 record containing the workload type and each seed's terminal outcome.
  """
  def run_chunk(kind, start_seed, count, ascension \\ 0)
      when kind in [:combat, :run] and is_integer(start_seed) and is_integer(count) and count > 0 do
    summarize_chunk(kind, outcomes(kind, start_seed, count, ascension))
  end

  def outcomes(kind, start_seed, count, ascension \\ 0) do
    deck = starting_deck(kind)

    for seed <- start_seed..(start_seed + count - 1),
        do: elem(replay(kind, seed, deck, nil, ascension), 0)
  end

  @doc false
  def replay(kind, seed, observer \\ nil, ascension \\ 0),
    do: replay(kind, seed, starting_deck(kind), observer, ascension)

  defp replay(kind, seed, {_, copies} = deck, observer, ascension) do
    {scenario_seed, rng} = RNG.next53(RNG.new(seed))
    {engine_seed, rng} = RNG.next53(rng)
    {policy_seed, _rng} = RNG.next53(rng)
    {initial, encounter} = setup(kind, deck, scenario_seed, engine_seed, ascension)
    trace = if observer, do: observer.start(initial, copies, @relics, encounter)
    {state, outcome, trace} = play(initial, RNG.new(policy_seed), 0, 0, observer, trace)
    {{seed, outcome}, if(observer, do: observer.finish(trace, state, seed, kind, outcome))}
  end

  def summarize_chunk(kind, outcomes) do
    {records, floors} =
      if kind == :run do
        Enum.map_reduce(outcomes, 0, fn
          {seed, {status, hp, decisions, act, {floor, bosses, deck, relics, reached}}}, total ->
            {{seed, {status, hp, decisions, act, {floor, bosses, deck, relics}}}, total + reached}
        end)
      else
        {outcomes, nil}
      end

    stats =
      Enum.reduce(
        records,
        %{wins: 0, losses: 0, truncated: 0, hp: 0, decisions: 0, act_ii: 0, act_iii: 0},
        fn {_seed, {status, hp, decisions, act, _details}}, stats ->
          stats
          |> Map.update!(status, &(&1 + 1))
          |> Map.update!(:hp, &(&1 + hp))
          |> Map.update!(:decisions, &(&1 + decisions))
          |> Map.update!(:act_ii, &(&1 + if(act >= 2, do: 1, else: 0)))
          |> Map.update!(:act_iii, &(&1 + if(act >= 3, do: 1, else: 0)))
        end
      )

    bytes = :erlang.term_to_binary({1, kind, records}, [:deterministic, {:minor_version, 2}])
    digest = :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)
    stats = if kind == :run, do: Map.put(stats, :total_floors, floors), else: stats
    Map.merge(stats, %{count: length(records), digest: digest})
  end

  def tactical_case(seed, ascension \\ 0) do
    {scenario_seed, rng} = RNG.next53(RNG.new(seed))
    {engine_seed, rng} = RNG.next53(rng)
    {search_seed, _rng} = RNG.next53(rng)
    {_, deck} = starting = starting_deck(:combat)
    {combat, encounter} = setup(:combat, starting, scenario_seed, engine_seed, ascension)

    %{
      combat: combat,
      encounter: encounter,
      deck: deck,
      relics: @relics,
      rng: RNG.new(search_seed)
    }
  end

  def campaign_case(seed, ascension \\ 0, character \\ "all") do
    {scenario_seed, rng} = RNG.next53(RNG.new(seed))
    {engine_seed, rng} = RNG.next53(rng)
    {policy_seed, _} = RNG.next53(rng)
    character = campaign_character(seed, character)
    %{"cards" => cards, "max_hp" => hp} = SpireML.Character.combat_starter(to_string(character))
    run = setup_run(deck(cards), scenario_seed, engine_seed, ascension, character, hp)
    {run, RNG.new(policy_seed)}
  end

  defp campaign_character(seed, "all"), do: elem(@characters, rem(seed, tuple_size(@characters)))

  for character <- Tuple.to_list(@characters) do
    defp campaign_character(_seed, unquote(Atom.to_string(character))), do: unquote(character)
  end

  defp starting_deck(:combat), do: deck(SpireML.Character.combat_starter("ironclad")["cards"])
  defp starting_deck(:run), do: deck(@draft)

  defp deck(keys) do
    catalog = Cards.all()
    base = keys |> Enum.uniq() |> Enum.map(&Map.fetch!(catalog, &1))
    definitions = Enum.uniq_by(base ++ Enum.flat_map(base, &List.wrap(&1.upgrade)), & &1.key)
    copies = Enum.with_index(keys, fn key, index -> {"starting/#{index}", key} end)

    {Catalog.new(definitions, Map.new(copies)), Enum.map(copies, &elem(&1, 0))}
  end

  defp setup(:combat, {catalog, deck}, scenario_seed, engine_seed, ascension) do
    rng = RNG.new(scenario_seed)
    {index, rng} = RNG.next53(rng)
    key = elem(@encounters, rem(index, tuple_size(@encounters)))
    {encounter, _pools, rng} = Encounters.prepare(key, ascension, %{}, rng)
    {deck, _rng} = RNG.shuffle(rng, deck)
    state = State.put_zones(player_state(engine_seed), @player, Zones.new(draw: deck))

    {combat, _trace} =
      encounter
      |> Encounter.combat(state, catalog, @player, relics: Enum.map(@relics, &Relics.fetch!/1))
      |> Combat.start()

    {combat, encounter}
  end

  defp setup(:run, deck, scenario_seed, engine_seed, ascension),
    do: {setup_run(deck, scenario_seed, engine_seed, ascension, :ironclad, 10), nil}

  defp setup_run({catalog, deck}, scenario_seed, engine_seed, ascension, character, hp) do
    items = RunItems.new(player_state(engine_seed, hp), @player, catalog, deck)

    Run.board_game(items, Maps.generate(scenario_seed), character,
      seed: engine_seed,
      ascension: ascension
    )
  end

  defp player_state(seed, hp \\ 10), do: State.new(%{@player => Actor.new(:player, hp, hp)}, seed)

  defp play(%{phase: phase} = state, _rng, decisions, prior_floors, _observer, trace)
       when phase in [:won, :lost],
       do: {state, summarize(state, phase, decisions, prior_floors), trace}

  defp play(state, _rng, @decision_limit, prior_floors, _observer, trace),
    do: {state, summarize(state, :truncated, @decision_limit, prior_floors), trace}

  defp play(%Run{} = run, rng, decisions, prior_floors, observer, trace) do
    {action, rng} = pick(Run.legal_actions(run), rng, &run_priority(run, &1))
    next = Run.step(run, action)
    prior_floors = if next.region != run.region, do: prior_floors + run.floor, else: prior_floors
    trace = if observer, do: observer.record(trace, run, action, next)
    play(next, rng, decisions + 1, prior_floors, observer, trace)
  end

  defp play(%Combat{} = combat, rng, decisions, prior_floors, observer, trace) do
    {action, rng} = pick(Combat.legal_actions(combat), rng, &combat_priority(combat, &1))
    {next, effects} = Combat.step(combat, action)
    trace = if observer, do: observer.record(trace, combat, action, next, effects)
    play(next, rng, decisions + 1, prior_floors, observer, trace)
  end

  defp pick(actions, rng, priority) do
    best = actions |> Enum.group_by(priority) |> Enum.min_by(&elem(&1, 0)) |> elem(1)
    {random, rng} = RNG.next53(rng)
    {best |> Enum.sort() |> Enum.at(rem(random, length(best))), rng}
  end

  defp combat_priority(combat, {:play, action}) do
    card = Catalog.card!(combat.catalog, combat.state, action.copy)
    actor = State.actor!(combat.state, combat.player)

    case card.kind do
      :power -> 0
      :skill when actor.hp <= 5 -> 1
      :attack -> 2
      _ -> 3
    end
  end

  defp combat_priority(_combat, :lock_die), do: 0
  defp combat_priority(_combat, :end_turn), do: 9
  defp combat_priority(_combat, _action), do: 3

  defp run_priority(run, {:combat, action}), do: combat_priority(run.combat, action)
  defp run_priority(_run, :advance_region), do: 0
  defp run_priority(_run, :finish_combat), do: 0
  defp run_priority(_run, {:skip_reward, kind}) when kind in [:normal, :upgraded_normal], do: -1
  defp run_priority(_run, {:claim_reward, _kind}), do: 0
  defp run_priority(_run, {:claim_reward, _kind, _action}), do: 0
  defp run_priority(_run, {:reveal_reward, _kind}), do: 1
  defp run_priority(run, :rest), do: if(hp(run.items.state) <= 7, do: 0, else: 2)
  defp run_priority(_run, {:skip_reward, _kind}), do: 5
  defp run_priority(_run, {:activate_relic, _key}), do: 5
  defp run_priority(_run, _action), do: 1

  defp summarize(%Combat{} = combat, phase, decisions, _prior_floors) do
    enemies = Enum.map(combat.enemy_order, &State.actor!(combat.state, &1).hp)
    {status(phase), hp(combat.state), decisions, 1, {combat.turn, enemies}}
  end

  defp summarize(%Run{} = run, phase, decisions, prior_floors) do
    items = run.items
    state = if run.combat, do: run.combat.state, else: items.state
    deck = Enum.map(items.deck, &Catalog.card!(items.catalog, items.state, &1).key)
    details = {run.floor, run.bosses_defeated, deck, items.order, prior_floors + run.floor}
    {status(phase), hp(state), decisions, Map.fetch!(@acts, run.region), details}
  end

  defp hp(state), do: State.actor!(state, @player).hp
  defp status(:won), do: :wins
  defp status(:lost), do: :losses
  defp status(:truncated), do: :truncated
end
