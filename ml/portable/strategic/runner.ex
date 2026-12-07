defmodule SpireML.Strategic.Runner do
  @moduledoc "Plays seeded Acts I–III campaigns and records both levels of public decisions."
  alias Spire.{Consequence, ModelObservation, RNG, Run, RunMap}
  alias SpireML.Strategic.{Analytics, Policy}
  alias SpireML.Tactical.{Baseline, Belief, Position, Search}

  @acts [:exordium, :city, :beyond]
  @boss_credit 2
  @card_rewards [:normal, :upgraded_normal, :rare, :colorless]

  def play(run, rng, strategy, guide, search, limit, options \\ []) do
    start(run, rng, settings(strategy, guide, search, limit, options, 0), limit, nil, options)
  end

  @doc "Executes recorded public action indices through the same transitions as self-play."
  def replay_actions(run, strategic_selected, combat_selected_lists, limit, options)
      when is_list(strategic_selected) and is_list(combat_selected_lists) do
    replay = %{strategic: strategic_selected, combats: combat_selected_lists, active: []}
    settings = settings(nil, nil, [], limit, Keyword.put(options, :collect, false), 0)
    {:ok, start(run, RNG.new(0), settings, limit, replay, options)}
  catch
    {:recorded_actions, reason} -> {:error, reason}
  end

  def replay_actions(_run, _strategic, _combats, _limit, _options),
    do: {:error, "Expected Strategic and combat action lists."}

  defp start(run, rng, settings, limit, replay, options) do
    {seed, strategic_rng} = RNG.next53(rng)
    observer = settings.observer

    capture =
      if observer do
        initialize =
          Keyword.get(
            options,
            :initialize_capture,
            &observer.start(&1, &1.items.deck, &1.items.order, nil)
          )

        initialize.(run)
      end

    campaign = %{
      capture: capture,
      replay: replay,
      steps: 0,
      strategic_rng: strategic_rng,
      combat_seeds: RNG.new(seed),
      combat_rng: nil,
      combat_steps: 0,
      known_deck: MapSet.new(),
      starting_deck_size: 0,
      decisions: [],
      combat_decisions: [],
      combats: [],
      cleared: MapSet.new(),
      bosses: MapSet.new(),
      decision_mix: %{},
      analytics: Analytics.start(run),
      initial_relics: run.items.relic_history,
      preview_fallbacks: 0,
      handoff_decisions: 0
    }

    course_floors =
      Enum.sum(
        for act <- @acts, do: 1 + Enum.max_by(Map.values(run.maps[act].rooms), & &1.row).row
      )

    play(run, campaign, settings, limit, course_floors)
  end

  def resume({run, campaign, left, course_floors}, strategy, guide, search, options) do
    play(
      run,
      campaign,
      settings(strategy, guide, search, left, options, campaign.steps),
      left,
      course_floors
    )
  end

  @doc "Extracts completed records from a continuation in playback order."
  def drain({run, campaign, left, course_floors}) do
    records = %{
      strategic: Enum.reverse(campaign.decisions),
      combats: Enum.reverse(campaign.combats)
    }

    {records, {run, %{campaign | decisions: [], combats: []}, left, course_floors}}
  end

  defp settings(strategy, guide, search, limit, options, steps) do
    %{
      slice_end: if(slice = Keyword.get(options, :slice), do: steps + slice),
      policy: strategy,
      guide: guide,
      search: search,
      collect: Keyword.get(options, :collect, true),
      visit: Keyword.get(options, :visit),
      observer: Keyword.get(options, :observer),
      sample_combat: Keyword.get(options, :sample_combat, Keyword.get(options, :collect, true)),
      strategic_frame: Keyword.get(options, :strategic_frame, &Function.identity/1),
      strategic_record: Keyword.get(options, :strategic_record, &Function.identity/1),
      tactical_frame: Keyword.get(options, :tactical_frame, &Function.identity/1),
      combat_limit: Keyword.get(options, :combat_limit, limit)
    }
  end

  def frame(run) do
    observation = ModelObservation.observe(run)
    frame(run, observation, public_actions(observation))
  end

  defp frame(run, observation, actions) do
    previews =
      Enum.map(actions, fn reference ->
        Consequence.preview(run, ModelObservation.engine_action(run, reference))
      end)

    %{observation: observation, actions: actions, previews: previews}
  end

  defp public_actions(observation),
    do: observation.legal_actions.items |> Enum.sort() |> decision_actions()

  defp decision_actions(actions) do
    automatic = Enum.find(actions, &free_gold?/1) || Enum.find(actions, &reward_reveal?/1)

    cond do
      automatic -> [automatic]
      :advance_region in actions -> List.delete(actions, :end_run)
      true -> actions
    end
  end

  defp free_gold?(action), do: action in [{:claim_reward, :gold}, {:item, :claim_gold}]

  defp reward_reveal?({:reveal_reward, _}), do: true
  defp reward_reveal?({:item, {:reveal_encounter_reward, _}}), do: true
  defp reward_reveal?(_), do: false

  def value(floors, boss_clears, won, course_floors) do
    win = if(won, do: 1.0, else: 0.0)
    [if(won, do: 1.0, else: progress(floors, boss_clears, course_floors)), win]
  end

  def progress_units(floors, boss_clears), do: floors + @boss_credit * boss_clears

  def progress_scale(course_floors), do: progress_units(course_floors, length(@acts))

  defp progress(floors, boss_clears, course_floors),
    do: min(progress_units(floors, boss_clears) / progress_scale(course_floors), 1.0)

  defp play(%{phase: phase} = run, campaign, settings, _left, course_floors)
       when phase in [:won, :lost],
       do: finish(campaign, run, phase, course_floors, settings)

  defp play(run, campaign, settings, 0, course_floors),
    do: finish(campaign, run, :decision_limit, course_floors, settings)

  defp play(run, %{steps: steps} = campaign, %{slice_end: steps}, left, course_floors),
    do: {:continue, {run, campaign, left, course_floors}}

  defp play(%{phase: :combat} = run, campaign, settings, left, course_floors) do
    case combat_step(run, campaign, settings) do
      {:halt, reason} -> finish(campaign, run, reason, course_floors, settings)
      {action, campaign} -> advance(run, action, campaign, settings, left, course_floors)
    end
  end

  defp play(run, campaign, settings, left, course_floors) do
    # Forced moves need no public reference. Keep action ordering and filters
    # shared for both policy decisions and recorded playback.
    case run |> Run.legal_actions() |> Enum.sort() |> decision_actions() do
      [] ->
        finish(campaign, run, :no_run_actions, course_floors, settings)

      [action] ->
        advance(run, action, campaign, settings, left, course_floors)

      _ ->
        observation = ModelObservation.observe(run)
        actions = public_actions(observation)
        {reference, campaign} = strategic_choice(run, observation, actions, campaign, settings)
        action = ModelObservation.engine_action(run, reference)
        advance(run, action, campaign, settings, left, course_floors)
    end
  end

  defp strategic_choice(_run, _observation, [action], campaign, _settings),
    do: {action, campaign}

  defp strategic_choice(_run, _observation, actions, %{replay: replay} = campaign, _settings)
       when replay != nil do
    {reference, rest} = Position.take_recorded_action!(actions, replay.strategic)
    {reference, put_in(campaign.replay.strategic, rest)}
  end

  defp strategic_choice(run, observation, actions, campaign, settings) do
    frame = frame(run, observation, actions)
    if settings.visit, do: settings.visit.(run, frame)
    input = settings.strategic_frame.(frame)
    {selected, behavior, rng} = Policy.choose(settings.policy, input, campaign.strategic_rng)

    decisions =
      if settings.collect do
        decision = %{
          frame: settings.strategic_record.(input),
          selected: selected,
          behavior: behavior,
          floors: MapSet.size(campaign.cleared),
          boss_clears: count_cleared_bosses(campaign)
        }

        [decision | campaign.decisions]
      else
        campaign.decisions
      end

    {Enum.fetch!(actions, selected), %{campaign | decisions: decisions, strategic_rng: rng}}
  end

  defp advance(run, action, campaign, settings, left, course_floors) do
    {next, capture} = step(run, action, settings.observer, campaign.capture)
    campaign = %{campaign | capture: capture, steps: campaign.steps + 1}
    campaign = credit(campaign, run, next)
    mix = count_decision(campaign.decision_mix, run, action, next)
    analytics = Analytics.record(campaign.analytics, run, action, next)
    campaign = %{campaign | decision_mix: mix, analytics: analytics}

    campaign =
      if next.phase == :combat and run.phase != :combat do
        campaign = enter_combat(campaign)
        {seed, seeds} = RNG.next53(campaign.combat_seeds)

        %{
          campaign
          | combat_rng: RNG.new(seed),
            combat_seeds: seeds,
            known_deck: MapSet.new(next.items.deck),
            starting_deck_size: length(next.items.deck),
            combat_decisions: [],
            combat_steps: 0
        }
      else
        campaign
      end

    play(next, campaign, settings, left - 1, course_floors)
  end

  defp enter_combat(%{replay: nil} = campaign), do: campaign

  defp enter_combat(%{replay: %{active: [], combats: [actions | rest]} = replay} = campaign)
       when is_list(actions),
       do: %{campaign | replay: %{replay | active: actions, combats: rest}}

  defp enter_combat(_campaign),
    do: throw({:recorded_actions, "Missing recorded action list for combat."})

  defp step(run, {:item, {:die_control, source, _}} = action, observer, capture) do
    {next, capture} = transition(run, action, observer, capture)

    # A known face is a commitment in self-play. Rerolling reveals new
    # information, so the policy still gets to choose what to do afterward.
    case run.items.state.die_controls[source].mode do
      :reroll -> {next, capture}
      _ -> transition(next, {:item, :lock_event_die}, observer, capture)
    end
  end

  defp step(run, action, observer, capture), do: transition(run, action, observer, capture)

  defp transition(run, action, observer, capture) do
    next = Run.step(run, action)
    {next, if(observer, do: observer.record(capture, run, action, next))}
  end

  defp combat_step(run, campaign, settings) do
    actions = Run.legal_actions(run)

    cond do
      :finish_combat in actions ->
        if campaign.replay && campaign.replay.active != [],
          do: throw({:recorded_actions, "Unused recorded actions at the end of combat."})

        outcome = Position.outcome(run.combat)
        value = [if(outcome.won, do: 1.0, else: 0.0), outcome.hp_fraction]
        rows = Enum.map(Enum.reverse(campaign.combat_decisions), &Map.put(&1, :value, value))

        combat = %{
          outcome: outcome,
          decisions: rows,
          deck_size: campaign.starting_deck_size,
          act: run.region,
          floor: run.floor
        }

        {:finish_combat, %{campaign | combats: [combat | campaign.combats], combat_decisions: []}}

      actions == [] ->
        {:halt, :no_combat_actions}

      campaign.combat_steps >= settings.combat_limit ->
        {:halt, :combat_limit}

      Enum.all?(actions, &match?({:combat, _}, &1)) ->
        tactical_step(run, campaign, settings)

      true ->
        action = bridge_action(actions)

        {action,
         %{
           campaign
           | handoff_decisions: campaign.handoff_decisions + 1,
             combat_steps: campaign.combat_steps + 1
         }}
    end
  end

  defp tactical_step(run, %{replay: replay} = campaign, _settings) when replay != nil do
    combat = run.combat
    actions = Position.action_references(combat)
    {reference, rest} = Position.take_recorded_action!(actions, replay.active)
    action = {:combat, ModelObservation.engine_action(combat, reference)}
    campaign = put_in(campaign.replay.active, rest)
    {action, %{campaign | combat_steps: campaign.combat_steps + 1}}
  end

  defp tactical_step(run, campaign, settings) do
    combat = run.combat
    frame = Position.frame(combat)
    view = frame.observation.state.zones[frame.observation.player]

    known_deck =
      Enum.reduce(
        ~w(hand known_top known_draw discard exhaust playing powers scry attached)a,
        campaign.known_deck,
        fn zone, known ->
          items = view[zone].items
          copies = if is_map(items) and not is_struct(items), do: Map.keys(items), else: items
          MapSet.union(known, MapSet.new(copies))
        end
      )

    {selected, policy, rng, fallback?} =
      tactical_choice(combat, known_deck, frame, campaign.combat_rng, settings)

    decisions =
      if settings.collect,
        do: [
          %{frame: settings.tactical_frame.(frame), policy: policy, selected: selected}
          | campaign.combat_decisions
        ],
        else: campaign.combat_decisions

    action =
      {:combat, ModelObservation.engine_action(combat, Enum.fetch!(frame.actions, selected))}

    {action,
     %{
       campaign
       | combat_rng: rng,
         known_deck: known_deck,
         combat_decisions: decisions,
         combat_steps: campaign.combat_steps + 1,
         preview_fallbacks: campaign.preview_fallbacks + if(fallback?, do: 1, else: 0)
     }}
  end

  defp tactical_choice(_combat, _deck, %{actions: [_]}, rng, _settings),
    do: {0, [1.0], rng, false}

  defp tactical_choice(combat, deck, frame, rng, settings) do
    if not Position.terminal?(combat) and Belief.accounted?(frame.observation, deck) do
      search =
        Keyword.merge(settings.search, root_frame: frame, root_noise: settings.sample_combat)

      {result, rng} = Search.run(combat, deck, rng, settings.guide, search)

      if settings.sample_combat do
        {index, rng} = Policy.sample(result.policy, rng)
        {index, result.policy, rng, false}
      else
        {Enum.find_index(frame.actions, &(&1 == result.action)), result.policy, rng, false}
      end
    else
      action = Baseline.greedy_action(frame)
      policy = Enum.map(frame.actions, &if(&1 == action, do: 1.0, else: 0.0))
      {Enum.find_index(frame.actions, &(&1 == action)), policy, rng, true}
    end
  end

  defp bridge_action(actions) do
    # Search runs on Combat. Run-layer handoffs resume that same Combat after
    # its item resolver has settled, without fabricating MCTS visit targets.
    Enum.min_by(Enum.sort(actions), fn
      action when action in [:open_combat_item, :resume_combat_item] ->
        0

      {:combat_item, {kind, _}} when kind in [:claim_potion_offer, :claim_run_reward] ->
        1

      {:combat_item, action} when action in [:buy_item, :claim_gold] ->
        1

      {:combat_item, {kind, _}} when kind in [:skip_potion_offer, :discard_potion, :use_potion] ->
        3

      _ ->
        2
    end)
  end

  defp credit(campaign, run, next) do
    bosses =
      if next.region == run.region and next.bosses_defeated > run.bosses_defeated,
        do: MapSet.put(campaign.bosses, run.region),
        else: campaign.bosses

    cleared =
      cond do
        next.phase in [:travel, :boss_defeated] ->
          MapSet.put(campaign.cleared, {next.region, next.floor})

        next.phase != :lost and next.region == run.region and next.floor > run.floor and
            run.floor > 0 ->
          MapSet.put(campaign.cleared, {run.region, run.floor})

        true ->
          campaign.cleared
      end

    %{campaign | cleared: cleared, bosses: bosses}
  end

  defp count_decision(mix, run, action, next) do
    mix =
      case decision_kind(action, run.items.pending) do
        nil -> mix
        kind -> Map.update(mix, kind, 1, &(&1 + 1))
      end

    if next.phase == :encounter and next.floor > run.floor and
         RunMap.room!(next.maps[next.region], next.position).kind == :elite do
      Map.update(mix, :elites_entered, 1, &(&1 + 1))
    else
      mix
    end
  end

  defp decision_kind({:claim_reward, kind, {:claim_run_reward, _}}, _)
       when kind in @card_rewards,
       do: :card_claims

  defp decision_kind({:skip_reward, kind}, _) when kind in @card_rewards, do: :card_skips

  defp decision_kind({layer, {:claim_run_reward, _}}, %{kind: kind})
       when layer in [:item, :combat_item] and kind in @card_rewards,
       do: :card_claims

  defp decision_kind({layer, :skip_run_reward}, %{kind: kind})
       when layer in [:item, :combat_item] and kind in @card_rewards,
       do: :card_skips

  defp decision_kind({layer, {:skip_encounter_reward, kind}}, _)
       when layer in [:item, :combat_item] and kind in @card_rewards,
       do: :card_skips

  defp decision_kind({:claim_reward, :gold}, _), do: :gold_claims
  defp decision_kind({:skip_reward, :gold}, _), do: :gold_skips

  defp decision_kind({layer, :claim_gold}, _) when layer in [:item, :combat_item],
    do: :gold_claims

  defp decision_kind({layer, :skip_encounter_gold}, _) when layer in [:item, :combat_item],
    do: :gold_skips

  defp decision_kind({layer, :skip_run_reward}, %{kind: :gold})
       when layer in [:item, :combat_item],
       do: :gold_skips

  defp decision_kind(:rest, _), do: :rests
  defp decision_kind({:smith, _}, _), do: :smiths
  defp decision_kind({:shop, {:buy_shop_item, _}}, _), do: :shop_buys
  defp decision_kind({:shop, {:shop_remove, _}}, _), do: :shop_removals
  defp decision_kind(_, _), do: nil

  defp finish(campaign, run, phase, course_floors, settings) do
    if campaign.replay && campaign.replay != %{strategic: [], combats: [], active: []},
      do: throw({:recorded_actions, "Unused recorded actions at the end of the campaign."})

    complete = phase in [:won, :lost]
    won = phase == :won and Enum.all?(@acts, &(&1 in campaign.bosses))
    floors = MapSet.size(campaign.cleared)
    bosses = count_cleared_bosses(campaign)
    [_, win] = value = value(floors, bosses, won, course_floors)

    strategic =
      cond do
        settings.slice_end -> Enum.reverse(campaign.decisions)
        complete -> label_decisions(campaign.decisions, floors, bosses, course_floors, win)
        true -> []
      end

    %{
      status: phase,
      final_run: run,
      capture: campaign.capture,
      steps: campaign.steps,
      won: won,
      floors: floors,
      course_floors: course_floors,
      boss_clears: Map.new(@acts, &{&1, &1 in campaign.bosses}),
      value: value,
      strategic: strategic,
      capped_strategic:
        if(not complete and is_nil(settings.slice_end), do: selected(campaign.decisions)),
      pending_combat: if(run.phase == :combat, do: selected(campaign.combat_decisions)),
      combats: Enum.reverse(campaign.combats),
      decision_mix: campaign.decision_mix,
      analytics:
        Analytics.finish(campaign.analytics, run, campaign.initial_relics, campaign.decision_mix),
      preview_fallbacks: campaign.preview_fallbacks,
      handoff_decisions: campaign.handoff_decisions
    }
  end

  defp label_decisions(decisions, floors, bosses, course_floors, win) do
    {rows, _, _, _} =
      Enum.reduce(decisions, {[], floors, bosses, true}, fn decision, acc ->
        {rows, next_floors, next_bosses, done} = acc

        row =
          Map.merge(decision, %{
            done: done,
            step_progress:
              progress(
                next_floors - decision.floors,
                next_bosses - decision.boss_clears,
                course_floors
              ),
            step_win: if(done, do: win, else: 0.0),
            value: [
              progress(floors - decision.floors, bosses - decision.boss_clears, course_floors),
              win
            ]
          })

        {[row | rows], decision.floors, decision.boss_clears, false}
      end)

    rows
  end

  defp selected(rows), do: Enum.reverse(rows) |> Enum.map(& &1.selected)

  defp count_cleared_bosses(campaign), do: MapSet.size(campaign.bosses)
end
