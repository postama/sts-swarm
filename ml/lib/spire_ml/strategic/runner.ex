defmodule SpireML.Strategic.Runner do
  @moduledoc "Plays seeded Acts I–III campaigns and records both levels of public decisions."
  alias Spire.{Consequence, ModelObservation, RNG, Run}
  alias SpireML.Strategic.Policy
  alias SpireML.Tactical.{Baseline, Belief, Position, Search}

  @acts [:exordium, :city, :beyond]
  @boss_credit 2

  def play(run, rng, strategy, guide, search, limit, options \\ []) do
    {seed, strategic_rng} = RNG.next53(rng)

    campaign = %{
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
      preview_fallbacks: 0,
      handoff_decisions: 0
    }

    settings = %{
      policy: strategy,
      guide: guide,
      search: search,
      collect: Keyword.get(options, :collect, true),
      combat_limit: Keyword.get(options, :combat_limit, limit)
    }

    course_floors =
      Enum.sum(
        for act <- @acts, do: 1 + Enum.max_by(Map.values(run.maps[act].rooms), & &1.row).row
      )

    play(run, campaign, settings, limit, course_floors)
  end

  def frame(run) do
    observation = ModelObservation.observe(run)
    actions = Enum.sort(observation.legal_actions.items)
    actions = if :advance_region in actions, do: List.delete(actions, :end_run), else: actions

    previews =
      Enum.map(actions, fn reference ->
        Consequence.preview(run, ModelObservation.engine_action(run, reference))
      end)

    %{observation: observation, actions: actions, previews: previews}
  end

  def value(floors, boss_clears, won, course_floors) do
    win = if(won, do: 1.0, else: 0.0)
    [if(won, do: 1.0, else: progress(floors, boss_clears, course_floors)), win]
  end

  defp progress(floors, boss_clears, course_floors) do
    min(
      (floors + @boss_credit * boss_clears) / (course_floors + @boss_credit * length(@acts)),
      1.0
    )
  end

  defp play(%{phase: phase}, campaign, _settings, _left, course_floors)
       when phase in [:won, :lost],
       do: finish(campaign, phase, course_floors)

  defp play(_run, campaign, _settings, 0, course_floors),
    do: finish(campaign, :decision_limit, course_floors)

  defp play(%{phase: :combat} = run, campaign, settings, left, course_floors) do
    case combat_step(run, campaign, settings) do
      {:halt, reason} -> finish(campaign, reason, course_floors)
      {action, campaign} -> advance(run, action, campaign, settings, left, course_floors)
    end
  end

  defp play(run, campaign, settings, left, course_floors) do
    case frame(run) do
      %{actions: []} ->
        finish(campaign, :no_run_actions, course_floors)

      %{actions: [action]} ->
        advance(
          run,
          ModelObservation.engine_action(run, action),
          campaign,
          settings,
          left,
          course_floors
        )

      frame ->
        {selected, behavior, rng} = Policy.choose(settings.policy, frame, campaign.strategic_rng)
        action = ModelObservation.engine_action(run, Enum.fetch!(frame.actions, selected))

        decisions =
          if settings.collect do
            decision = %{
              frame: frame,
              selected: selected,
              behavior: behavior,
              floors: MapSet.size(campaign.cleared),
              boss_clears: count_cleared_bosses(campaign)
            }

            [decision | campaign.decisions]
          else
            campaign.decisions
          end

        advance(
          run,
          action,
          %{campaign | decisions: decisions, strategic_rng: rng},
          settings,
          left,
          course_floors
        )
    end
  end

  defp advance(run, action, campaign, settings, left, course_floors) do
    next = Run.step(run, action)
    campaign = credit(campaign, run, next)

    campaign =
      if next.phase == :combat and run.phase != :combat do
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

  defp combat_step(run, campaign, settings) do
    actions = Run.legal_actions(run)

    cond do
      :finish_combat in actions ->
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

    {action, policy, rng, fallback?} =
      tactical_choice(combat, known_deck, frame, campaign.combat_rng, settings)

    decisions =
      if settings.collect,
        do: [%{frame: frame, policy: policy} | campaign.combat_decisions],
        else: campaign.combat_decisions

    action = {:combat, ModelObservation.engine_action(combat, action)}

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

  defp tactical_choice(_combat, _deck, %{actions: [action]}, rng, _settings),
    do: {action, [1.0], rng, false}

  defp tactical_choice(combat, deck, frame, rng, settings) do
    if not Position.terminal?(combat) and Belief.accounted?(frame.observation, deck) do
      {result, rng} = Search.run(combat, deck, rng, settings.guide, settings.search)

      if settings.collect and combat.turn < Keyword.get(settings.search, :greedy_after_turn, 3) do
        {index, rng} = Policy.sample(result.policy, rng)
        {Enum.fetch!(frame.actions, index), result.policy, rng, false}
      else
        {result.action, result.policy, rng, false}
      end
    else
      action = Baseline.greedy_action(frame)
      policy = Enum.map(frame.actions, &if(&1 == action, do: 1.0, else: 0.0))
      {action, policy, rng, true}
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

  defp finish(campaign, phase, course_floors) do
    complete = phase in [:won, :lost]
    won = phase == :won and Enum.all?(@acts, &(&1 in campaign.bosses))
    floors = MapSet.size(campaign.cleared)
    bosses = count_cleared_bosses(campaign)
    [_, win] = value = value(floors, bosses, won, course_floors)

    strategic =
      if complete do
        for decision <- Enum.reverse(campaign.decisions) do
          remaining =
            progress(floors - decision.floors, bosses - decision.boss_clears, course_floors)

          Map.put(decision, :value, [remaining, win])
        end
      else
        []
      end

    %{
      status: phase,
      won: won,
      floors: floors,
      boss_clears: Map.new(@acts, &{&1, &1 in campaign.bosses}),
      value: value,
      strategic: strategic,
      combats: Enum.reverse(campaign.combats),
      preview_fallbacks: campaign.preview_fallbacks,
      handoff_decisions: campaign.handoff_decisions
    }
  end

  defp count_cleared_bosses(campaign), do: MapSet.size(campaign.bosses)
end
