defmodule SpireSwarm.Trace do
  @moduledoc "Projects one deterministic replay into a browser-local play-by-play."

  alias Spire.{Action, Card, Catalog, Combat, EnemyIntent, EnemyMove, EnemyPattern}
  alias Spire.{ModelObservation, Program, RNG, Run, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.Encounters
  alias SpireML.Tactical.{Position, Trajectory}
  alias SpireSwarm.{CampaignSelfPlay, Experience, Rollout, Tactical}

  @localization Path.expand(
                  "../../../assets/board_game_mod/resources/localization/eng",
                  __DIR__
                )
  @name_files ~w(DefaultMod-Card-Strings.json DefaultMod-Relic-Strings.json DefaultMod-Potion-Strings.json)
  @bestiary Path.join(@localization, "Bestiary-Monsters.json")
  for path <- [@bestiary | Enum.map(@name_files, &Path.join(@localization, &1))],
      do: @external_resource(path)

  @names Map.new(
           Enum.flat_map(@name_files, fn file ->
             for {key, %{"NAME" => name}} <-
                   JSON.decode!(File.read!(Path.join(@localization, file))),
                 do: {key, name}
           end) ++
             for(
               %{"id" => key, "name" => name} <-
                 JSON.decode!(File.read!(@bestiary))["monsters"],
               do: {key, name}
             )
         )

  @acts %{exordium: 1, city: 2, beyond: 3, ending: 4}
  @outcomes %{wins: :won, losses: :lost, truncated: :capped}

  def run(kind, seed, ascension \\ 0) do
    {_, trace} = Rollout.replay(kind, seed, __MODULE__, ascension)
    trace
  end

  def verified(kind, seed, start, count, digest, ascension \\ 0)

  def verified(kind, seed, start, count, digest, ascension)
      when is_integer(start) and is_integer(count) and count > 0 and seed >= start and
             seed - start < count do
    {record, trace} = Rollout.replay(kind, seed, __MODULE__, ascension)

    before =
      if seed == start, do: [], else: Rollout.outcomes(kind, start, seed - start, ascension)

    after_count = start + count - seed - 1

    later =
      if after_count == 0, do: [], else: Rollout.outcomes(kind, seed + 1, after_count, ascension)

    if Rollout.summarize_chunk(kind, before ++ [record | later]).digest == digest do
      Map.put(trace, :verification, :chunk_digest)
    else
      %{error: "Replay did not match the reported chunk digest."}
    end
  end

  def verified(_kind, _seed, _start, _count, _digest, _ascension),
    do: %{error: "Seed is outside this chunk."}

  def tactical(seed, guide, options, expected) do
    ascension = Keyword.get(options, :ascension, 0)
    {game, initial} = tactical_start(seed, ascension)

    {episode, final, trace} =
      Tactical.trace(game, seed, guide, options, initial, &tactical_step/3)

    if is_nil(expected) or episode == expected do
      [^seed, _, decisions, value, _] = episode
      trace = finish_tactical(trace, final, seed, decisions, value)
      if expected, do: Map.put(trace, :verification, :experience_record), else: trace
    else
      %{error: "Replay did not match the recorded Tactical experience."}
    end
  end

  def tactical_playback(seed, selected, expected, ascension \\ 0) do
    {game, initial} = tactical_start(seed, ascension)
    limit = Tactical.experience_limit()

    case Trajectory.replay_actions(game.combat, selected, limit, initial, &tactical_step/3) do
      {:ok, {final, left, trace}} ->
        outcome = Position.outcome(final)

        value =
          if Position.terminal?(final), do: [if(outcome.won, do: 1, else: 0), outcome.hp_fraction]

        decisions = limit - left

        if matches_summary?(%{hp: outcome.hp, decisions: decisions, value: value}, expected) do
          finish_tactical(trace, final, seed, decisions, value)
          |> Map.put(:verification, :recorded_actions)
        else
          %{error: "Playback did not match the recorded Tactical summary."}
        end

      {:error, reason} ->
        %{error: reason}
    end
  end

  defp tactical_start(seed, ascension) do
    %{combat: combat, deck: deck, relics: relics, encounter: encounter} =
      game = Rollout.tactical_case(seed, ascension)

    {game, start(combat, deck, relics, encounter)}
  end

  defp tactical_step(capture, before, reference) do
    action = ModelObservation.engine_action(before, reference)
    {next, effects} = Combat.step(before, action)
    {record(capture, before, action, next, effects), next}
  end

  defp finish_tactical(trace, final, seed, decisions, value) do
    status =
      case value do
        nil -> :truncated
        [win, _] when win == 1 -> :wins
        _ -> :losses
      end

    finish(trace, final, seed, :tactical_self_play, {status, nil, decisions, 1, nil})
  end

  def campaign_playback(seed, strategic, combats, expected, ascension \\ 0, character \\ "all") do
    options = [
      ascension: ascension,
      character: character,
      observer: __MODULE__,
      initialize_capture: &campaign_start(&1, false)
    ]

    case CampaignSelfPlay.replay(seed, strategic, combats, options) do
      {:ok, result} ->
        stats = CampaignSelfPlay.summary(result)

        if matches_summary?(stats, expected) do
          finish_campaign(seed, result, stats, :recorded_actions)
        else
          %{error: "Playback did not match the recorded campaign summary."}
        end

      {:error, reason} ->
        %{error: reason}
    end
  end

  defp matches_summary?(actual, expected) do
    actual == expected or
      Map.new(actual, fn {key, value} -> {Atom.to_string(key), value} end) == expected
  end

  def campaign(seed, strategic, tactical, options, expected) do
    {result, episode} = CampaignSelfPlay.play(seed, strategic, tactical, options, __MODULE__)
    verify_campaign(seed, result, episode, expected)
  end

  def verify_campaign(seed, result, episode, expected) do
    if Experience.digest(CampaignSelfPlay.encode_episode(episode)) == expected do
      [^seed, stats, _, _, _] = episode

      finish_campaign(seed, result, stats, :experience_record)
    else
      %{error: "Replay did not match the recorded campaign experience."}
    end
  end

  defp finish_campaign(seed, result, stats, verification) do
    status =
      cond do
        stats.wins == 1 -> :wins
        stats.losses == 1 -> :losses
        true -> :truncated
      end

    outcome = {status, stats.hp, stats.decisions, @acts[result.final_run.region], nil}

    result.capture
    |> finish(result.final_run, seed, :campaign_self_play, outcome)
    |> put_in([:summary, :floors_cleared], stats.total_floors)
    |> Map.put(:verification, verification)
  end

  @doc false
  def start(%Run{} = run, _deck, _relics, nil), do: campaign_start(run, true)

  def start(%Combat{} = combat, copies, relics, encounter) do
    %{
      deck: cards(combat, copies),
      relics: Enum.map(relics, &entity/1),
      battle: battle(encounter)
    }
  end

  defp campaign_start(run, stream),
    do: %{floors: [floor(run, :neow, run)], battle: nil, stream: stream}

  @doc false
  def record(trace, %Run{} = before, {:combat, action}, %Run{} = next) do
    # Run.step returns only the state. Recover the transient engine events
    # for the inspected seed, including automatic card plays and turn resets.
    {_, effects} = Combat.step(before.combat, action)

    record(trace, before.combat, action, next.combat, effects)
  end

  def record(trace, %Run{} = before, {:combat_item, action}, %Run{} = next) do
    {_, _, effects} = RunItems.step_combat_item(before.items, before.combat, action)
    record(trace, before.combat, action, next.combat, effects)
  end

  def record(trace, %Run{combat: %Combat{} = before}, action, %Run{combat: %Combat{} = next}),
    do: record(trace, before, action, next, [])

  def record(trace, %Run{} = before, action, %Run{} = next) do
    trace =
      if next.position && {next.region, next.position} != {before.region, before.position} do
        room = RunMap.room!(next.maps[next.region], next.position)
        # Leaving a room settles its trace, including rewards and exit decisions.
        if trace.stream, do: stream_floor(hd(trace.floors))
        %{trace | floors: [floor(next, room.kind, before) | trace.floors]}
      else
        trace
      end

    trace =
      case {before.combat, next.combat} do
        {nil, %Combat{}} ->
          %{trace | battle: battle(run_encounter(before, next))}

        {%Combat{}, nil} ->
          update_floor(%{trace | battle: nil}, fn floor ->
            %{floor | combat: finish_battle(trace.battle, before.combat)}
          end)

        _ ->
          trace
      end

    update_floor(trace, fn floor ->
      decision = run_decision(before, action, next)
      after_resources = if action == :advance_region, do: floor.after, else: resources(next)
      cleared = floor.cleared or next.phase in [:travel, :boss_defeated, :won]

      %{floor | after: after_resources, cleared: cleared, decisions: [decision | floor.decisions]}
    end)
  end

  @doc false
  def record(trace, %Combat{} = before, action, %Combat{} = next, effects) do
    battle = trace.battle
    turns = battle.turns
    names = enemy_keys(battle, before)

    {turn, rest} =
      case turns do
        [%{number: number} = turn | rest] when number == before.turn -> {turn, rest}
        _ -> {turn_snapshot(before, names), turns}
      end

    turn =
      if not before.state.die.locked and next.state.die.locked and next.turn == before.turn do
        %{
          turn
          | die: next.state.die.face,
            enemies: enemies(next, enemy_keys(battle, next))
        }
      else
        turn
      end

    ending = turn.ending or action == :end_turn

    actions = [
      combat_action(before, action, names) | automatic_plays(before, next, action, effects)
    ]

    turn = %{turn | ending: ending, actions: Enum.reverse(actions, turn.actions)}

    turn = if ending, do: enemy_resources(turn, before, next, effects), else: turn
    %{trace | battle: %{battle | turns: [turn | rest]}}
  end

  @doc false
  def finish(trace, %Run{} = run, seed, kind, outcome) do
    trace =
      if trace.battle do
        update_floor(
          trace,
          &%{&1 | combat: finish_battle(trace.battle, run.combat), after: resources(run)}
        )
      else
        trace
      end

    if trace.stream, do: stream_floor(hd(trace.floors))
    floors = Enum.reverse(trace.floors)
    cleared = Enum.count(floors, &(&1.floor > 0 and &1.cleared))

    %{
      summary:
        summary(
          seed,
          kind,
          outcome,
          player(run),
          cleared,
          cards(run.items, run.items.deck),
          Enum.map(run.items.order, &entity/1)
        ),
      floors: Enum.map(floors, &finish_floor/1)
    }
  end

  def finish(trace, %Combat{} = combat, seed, kind, {status, _, _, _, _} = outcome) do
    %{
      summary:
        summary(
          seed,
          kind,
          outcome,
          player(combat),
          if(status == :wins, do: 1, else: 0),
          trace.deck,
          trace.relics
        ),
      combat: finish_battle(trace.battle, combat)
    }
  end

  defp summary(seed, workload, {status, _, decisions, act, _}, actor, floors, deck, relics) do
    %{
      workload: workload,
      seed: seed,
      outcome: Map.fetch!(@outcomes, status),
      hp: actor.hp,
      max_hp: actor.max_hp,
      decisions: decisions,
      floors_cleared: floors,
      acts_reached: act,
      final_deck: deck,
      relics: relics
    }
  end

  defp floor(run, kind, before) do
    %{
      act: Map.fetch!(@acts, run.region),
      floor: run.floor,
      room: run.position,
      kind: kind,
      before: resources(before),
      after: resources(run),
      cleared: false,
      decisions: [],
      combat: nil
    }
  end

  defp update_floor(%{floors: [floor | rest]} = trace, update),
    do: %{trace | floors: [update.(floor) | rest]}

  defp finish_floor(floor), do: %{floor | decisions: Enum.reverse(floor.decisions)}

  defp stream_floor(floor) do
    if Popcorn.JS.available?() do
      Popcorn.JS.send(%{"replayFloor" => floor |> finish_floor() |> JSON.encode!()})
    end
  end

  defp battle(encounter) do
    slots =
      encounter.members
      |> Enum.with_index(fn {enemy, _}, index -> {"@enemy/#{index}", enemy.key} end)
      |> Map.new()

    %{encounter: encounter.key, slots: slots, turns: []}
  end

  # The combat struct retains physical slots and mechanics, but drops the
  # definition keys. Recover the exact lineup from the pre-encounter RNG.
  defp run_encounter(%{event_encounter: %{encounter: keys}} = before, _next) when is_list(keys) do
    {value, rng} = RNG.random(before.rng)
    prepare_encounter(before, Enum.fetch!(keys, trunc(value * length(keys))), rng)
  end

  defp run_encounter(before, %{active_encounter: {_, key}}),
    do: prepare_encounter(before, key, before.rng)

  defp run_encounter(%{region: :exordium, floor: 1} = before, _next) do
    [key | _] = before.encounter_decks.exordium.first
    prepare_encounter(before, key, before.rng)
  end

  defp prepare_encounter(run, key, rng) do
    {encounter, _, _} = Encounters.prepare(key, run.ascension, run.enemy_pools, rng)
    encounter
  end

  defp finish_battle(battle, combat) do
    %{
      encounter: if(battle.encounter, do: label(battle.encounter)),
      outcome: if(combat.phase in [:won, :lost], do: combat.phase, else: :capped),
      turns:
        battle.turns
        |> Enum.reverse()
        |> Enum.map(fn turn ->
          turn |> Map.delete(:ending) |> Map.update!(:actions, &Enum.reverse/1)
        end)
    }
  end

  defp turn_snapshot(combat, names) do
    %{
      number: combat.turn,
      die: combat.state.die.face,
      hand: cards(combat, State.zones!(combat.state, combat.player).hand),
      enemies: enemies(combat, names),
      actions: [],
      ending: false,
      enemy_before: nil,
      enemy_after: nil
    }
  end

  defp enemy_resources(turn, before, next, effects) do
    owner = before.player

    {turn, _} =
      Enum.reduce_while(effects, {turn, hp_block(player(before))}, fn
        %{op: :turn_reset, player: ^owner, before: actor}, {turn, hp} ->
          turn = if turn.enemy_before, do: %{turn | enemy_after: hp_block(actor)}, else: turn
          {:halt, {turn, hp}}

        %{op: :lose_block, target: enemy}, {%{enemy_before: nil} = turn, hp}
        when enemy != owner ->
          {:cont, {%{turn | enemy_before: hp}, hp}}

        %{target: ^owner, after: %{hp: _, block: _} = actor}, {turn, _} ->
          {:cont, {turn, hp_block(actor)}}

        _, state ->
          {:cont, state}
      end)

    if turn.enemy_before && next.phase in [:won, :lost],
      do: %{turn | enemy_after: hp_block(player(next))},
      else: turn
  end

  defp enemy_keys(battle, combat) do
    Map.new(combat.enemy_order, fn id ->
      key =
        case combat.state.summons[id] do
          %{definition: %{key: key}} ->
            key

          nil ->
            Map.get(battle.slots, id, id)
        end

      {id, key}
    end)
  end

  defp enemies(combat, keys) do
    for id <- combat.enemy_order,
        actor = State.actor!(combat.state, id),
        actor.hp > 0 do
      %{
        id: id,
        name: enemy_name(keys[id]),
        hp: actor.hp,
        max_hp: actor.max_hp,
        block: actor.block,
        intent: intent(combat, id)
      }
    end
  end

  defp intent(combat, id) do
    case combat.enemy_tracks[id] do
      %{selection: nil} ->
        "Pending die"

      track ->
        move = EnemyPattern.move(combat.enemy_rules[id], track)
        idle = EnemyMove.idle_status(move, combat.state, EnemyIntent.bindings(id, combat.player))
        ops = intent_ops(move.body)

        cond do
          idle -> label(idle)
          ops == [] -> "Idle"
          true -> Enum.join(Enum.uniq(ops), ", ")
        end
    end
  end

  defp intent_ops(%Program{op: :sequence, arguments: rules}),
    do: Enum.flat_map(rules, &intent_ops/1)

  defp intent_ops(%Program{
         op: :hits,
         arguments: [_, _, amounts, %Spire.Quantity{expression: {:literal, count}}, _]
       }),
       do: ["Attack ×#{length(amounts) * count}"]

  defp intent_ops(%Program{op: :hits}), do: ["Attack"]
  defp intent_ops(%{op: op}), do: [label(op)]
  defp intent_ops(%struct{}), do: [struct |> Module.split() |> List.last() |> label()]

  defp combat_action(combat, {:play, %Action{} = action}, names) do
    card = card(combat, action.copy)
    target = if action.target, do: enemy_name(names[action.target] || action.target)
    text = "Play " <> card.name <> if(target, do: " → " <> target, else: "")
    text = if is_integer(action.x_energy), do: text <> " (X = #{action.x_energy})", else: text
    %{kind: :play, card: card, target: target, target_id: action.target, label: text}
  end

  defp combat_action(combat, {:discard, copy}, _names),
    do: %{kind: :discard, label: "Discard " <> card(combat, copy).name}

  defp combat_action(_combat, :end_turn, _names), do: %{kind: :end_turn, label: "End Turn"}
  defp combat_action(_combat, action, _names), do: decision(action)

  defp automatic_plays(before, next, action, effects) do
    played = for %{op: :card_started, card: copy} <- effects, do: copy

    played =
      case {action, played} do
        {{:play, %{copy: copy}}, [copy | automatic]} -> automatic
        _ -> played
      end

    Enum.map(played, fn copy ->
      definition =
        cond do
          known_card?(before, copy) -> card(before, copy)
          known_card?(next, copy) -> card(next, copy)
          true -> entity(copy)
        end

      %{kind: :automatic_play, card: definition, label: "Auto-play " <> definition.name}
    end)
  end

  defp known_card?(combat, copy),
    do: is_map_key(combat.catalog.copies, copy) or is_map_key(combat.state.card_instances, copy)

  defp run_decision(before, action, next) do
    description =
      case action do
        {:enter_room, room} ->
          %{kind: :enter_room, room: room, label: "Choose room #{room}"}

        {:ignore_path, relic, room} ->
          %{kind: :enter_room, room: room, label: "Use #{label(relic)} to choose room #{room}"}

        {:neow, choice} ->
          %{kind: :neow, choice: choice, label: "Neow: #{label(choice)}"}

        {:event, choice} ->
          event_choice(before, choice, nil)

        {:event, choice, payment} ->
          event_choice(before, choice, payment)

        {:smith, copy} ->
          %{
            kind: :smith,
            card: card(before.items, copy),
            label: "Smith " <> card(before.items, copy).name
          }

        {:reveal_reward, kind} ->
          reward(:reveal, kind, next.rewards.revealed[kind], next.items)

        {:skip_reward, kind} ->
          reward(:skip, kind, before.rewards.revealed[kind], before.items)

        {:claim_reward, kind} ->
          reward(:claim, kind, before.rewards.revealed[kind], before.items)

        {:claim_reward, kind, {:claim_run_reward, index}} ->
          reward(:claim, kind, before.rewards.revealed[kind], before.items, index)

        {:claim_reward, kind, {:choose_run_cards, copies}} ->
          reward(:claim, kind, before.rewards.revealed[kind], before.items)
          |> Map.put(:selected, cards(before.items, copies))

        {:claim_reward, kind, _} ->
          reward(:claim, kind, before.rewards.revealed[kind], before.items)

        {:item, {:claim_run_reward, index}} ->
          offer = before.items.pending
          reward(:claim, offer.kind, offer, before.items, index)

        {:item, :skip_run_reward} ->
          offer = before.items.pending
          reward(:skip, offer.kind, offer, before.items)

        {:item, {:choose_run_cards, copies}} ->
          %{kind: :choose_cards, selected: cards(before.items, copies), label: "Choose cards"}

        {:shop, {:buy_shop_item, index}} ->
          %{item: item, price: price} = Enum.fetch!(before.shop.stock, index)
          merchandise = entity(item.key)

          %{
            kind: :buy,
            item: merchandise,
            price: price,
            label: "Buy #{merchandise.name} for #{price} gold"
          }

        {:shop, {:shop_remove, copy}} ->
          removed = card(before.items, copy)
          %{kind: :remove, card: removed, label: "Remove " <> removed.name}

        {:shop, choice} ->
          decision(choice)

        {:item, choice} ->
          decision(choice)

        {:combat_item, choice} ->
          decision(choice)

        :advance_region ->
          %{kind: :advance_region, label: "Advance to Act #{Map.fetch!(@acts, next.region)}"}

        _ ->
          decision(action)
      end

    if before.items.deck != next.items.deck or
         before.items.state.card_instances != next.items.state.card_instances do
      old = cards(before.items, before.items.deck)
      new = cards(next.items, next.items.deck)

      description
      |> add_nonempty(:cards_added, new -- old)
      |> add_nonempty(:cards_removed, old -- new)
    else
      description
    end
  end

  defp event_choice(run, choice, payment) do
    event = run.event.definition.key

    %{
      kind: :event,
      event: event,
      choice: choice,
      label:
        "#{label(event)}: #{label(choice)}" <> if(payment, do: " (#{label(payment)})", else: "")
    }
  end

  defp reward(action, kind, offer, items, index \\ nil) do
    offered = offer_items(offer, items)
    selected = if is_integer(index), do: List.wrap(Enum.at(offered, index)), else: []
    text = "#{label(action)} #{label(kind)} reward"
    text = if action == :skip and is_nil(offer), do: text <> " without revealing it", else: text

    %{
      kind: :reward,
      action: action,
      reward: kind,
      revealed: not is_nil(offer),
      offered: offered,
      selected: selected,
      label: text
    }
  end

  defp offer_items(%{cards: choices} = offer, items) do
    Enum.map(choices, fn
      %Card{} = card ->
        entity(RunItems.preview_card(card, items, Map.get(offer, :upgraded, false)).key)

      item ->
        entity(item.key)
    end)
  end

  defp offer_items(%{candidates: copies}, items), do: cards(items, copies)
  defp offer_items(%Spire.Potion{key: key}, _items), do: [entity(key)]
  defp offer_items(_, _items), do: []

  defp decision(action) when is_atom(action), do: %{kind: action, label: label(action)}

  defp decision(action) when is_tuple(action) do
    [kind | arguments] = Tuple.to_list(action)
    %{kind: kind, label: Enum.map_join([kind | arguments], " · ", &label/1)}
  end

  defp add_nonempty(map, _key, []), do: map
  defp add_nonempty(map, key, values), do: Map.put(map, key, values)

  defp resources(run), do: Map.take(player(run), [:hp, :gold])
  defp hp_block(actor), do: Map.take(actor, [:hp, :block])
  defp player(%Run{combat: %Combat{} = combat}), do: player(combat)
  defp player(%Run{items: items}), do: State.actor!(items.state, items.owner)
  defp player(%Combat{} = combat), do: State.actor!(combat.state, combat.player)

  defp cards(owner, copies), do: Enum.map(copies, &card(owner, &1))
  defp card(owner, copy), do: entity(Catalog.card!(owner.catalog, owner.state, copy).key)

  defp entity(key), do: %{key: key, name: name(key)}

  defp name(key) do
    base = String.trim_trailing(key, "+")
    stripped = base |> String.replace_prefix("BoardGame:", "") |> String.replace_prefix("BG", "")

    name =
      @names[base] || @names["BoardGame:" <> base] || @names["BoardGame:" <> stripped] ||
        label(base)

    if base == key, do: name, else: name <> "+"
  end

  defp enemy_name(key) do
    canonical = key |> String.split("_", parts: 2) |> hd() |> String.trim_trailing("!")
    @names[key] || @names[canonical] || name(canonical)
  end

  defp label(value) when is_atom(value), do: value |> Atom.to_string() |> label()

  defp label(value) when is_binary(value) do
    value
    |> String.replace_prefix("BoardGame:", "")
    |> String.replace_prefix("BG", "")
    |> String.replace(~r/_[RGBPW](?=\+?$)/, "")
    |> String.replace(~r/([a-z])([A-Z])/, "\\1 \\2")
    |> String.replace("_", " ")
    |> String.split()
    |> Enum.map_join(" ", &String.capitalize/1)
  end

  defp label(value), do: inspect(value, limit: 8, printable_limit: 60)
end
