defmodule Spire.Combat do
  @moduledoc "Single-player fixed-intent combat phases with explicit reaction decisions."
  alias Spire.{
    Action,
    CardPlay,
    Catalog,
    Die,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    Resolver,
    RNG,
    State,
    Zones
  }

  @enforce_keys [:state, :catalog, :player, :enemy_order, :enemy_rules]
  defstruct [
    :state,
    :catalog,
    :player,
    :enemy_order,
    :enemy_rules,
    :acting_enemy,
    phase: :setup,
    turn: 0,
    hand_size: 5,
    energy_per_turn: 3,
    remaining_enemies: []
  ]

  @type t :: %__MODULE__{}
  @phases [
    :setup,
    :start_turn,
    :roll,
    :die_lock,
    :start_window,
    :play,
    :discard,
    :enemy_reset,
    :enemy_next,
    :enemy_body,
    :enemy_after,
    :won,
    :lost
  ]
  def phases, do: @phases

  def new(%State{} = state, %Catalog{} = catalog, player, enemy_order, enemy_rules, options \\ []) do
    combat =
      struct!(
        __MODULE__,
        Keyword.merge(options,
          state: state,
          catalog: catalog,
          player: player,
          enemy_order: enemy_order,
          enemy_rules: enemy_rules
        )
      )

    validate!(combat)
  end

  def validate!(%__MODULE__{} = combat) do
    players = for {id, actor} <- combat.state.actors, actor.role == :player, do: id
    enemies = for {id, actor} <- combat.state.actors, actor.role == :enemy, do: id

    unless players == [combat.player] and Enum.sort(enemies) == Enum.sort(combat.enemy_order) and
             length(Enum.uniq(combat.enemy_order)) == length(combat.enemy_order) and enemies != [] and
             Enum.sort(Map.keys(combat.enemy_rules)) == Enum.sort(enemies) and
             combat.phase in @phases and is_integer(combat.turn) and combat.turn >= 0 and
             is_integer(combat.hand_size) and combat.hand_size > 0 and
             is_integer(combat.energy_per_turn) and combat.energy_per_turn in 1..6 and
             Enum.all?(combat.remaining_enemies, &(&1 in enemies)) and
             length(Enum.uniq(combat.remaining_enemies)) == length(combat.remaining_enemies) and
             (is_nil(combat.acting_enemy) or combat.acting_enemy in enemies) do
      raise ArgumentError, "invalid single-player combat configuration"
    end

    unless (combat.phase != :setup or (combat.turn == 0 and combat.state.reactions.pending == [])) and
             (combat.phase in [:setup, :won, :lost] or combat.turn > 0) and
             (combat.phase not in [:enemy_body, :enemy_after] or not is_nil(combat.acting_enemy)) and
             (combat.phase not in [:won, :lost] or State.outcome(combat.state) == combat.phase) do
      raise ArgumentError, "inconsistent combat phase checkpoint"
    end

    Enum.each(combat.state.zones, fn {_id, zones} ->
      Zones.validate!(zones)

      Enum.each(
        zones.draw ++
          zones.hand ++ zones.discard ++ zones.exhaust ++ zones.playing ++ zones.powers,
        &Catalog.card!(combat.catalog, &1)
      )
    end)

    _ = State.zones!(combat.state, combat.player)

    Enum.each(combat.enemy_rules, fn {id, rule} ->
      _ = Program.bind_targets(rule, %{self: id, target: combat.player})
    end)

    combat
  end

  def start(%__MODULE__{phase: :setup} = combat), do: settle(combat, [], :execute)

  def legal_actions(%__MODULE__{} = combat) do
    cond do
      State.outcome(combat.state) != :ongoing or combat.phase in [:won, :lost, :setup] ->
        []

      combat.state.reactions.pending != [] ->
        Enum.map(Reactions.available(combat.state), &{:reaction, &1})

      combat.phase == :play ->
        Enum.map(
          CardPlay.legal_actions(combat.state, combat.catalog, combat.player),
          &{:play, &1}
        ) ++ [:end_turn]

      combat.phase == :discard ->
        Enum.map(State.zones!(combat.state, combat.player).hand, &{:discard, &1})

      true ->
        []
    end
  end

  def step(%__MODULE__{} = combat, action) do
    unless action in legal_actions(combat), do: raise(ArgumentError, "illegal combat action")
    {combat, trace} = act(combat, action, :execute)
    settle(combat, trace, :execute)
  end

  def preview(%__MODULE__{} = combat, action) do
    unless action in legal_actions(combat), do: raise(ArgumentError, "illegal combat action")

    result =
      case act(combat, action, :preview) do
        {next, trace} -> settle(next, trace, :preview)
        boundary -> boundary
      end

    case result do
      {next, trace} ->
        %{observation: observe(next), trace: trace}

      {:chance, next, trace, effect} ->
        %{
          status: :requires_chance,
          observation: observe(next),
          trace: trace,
          blocked_effect: effect
        }
    end
  end

  def observe(%__MODULE__{} = combat) do
    zones = State.zones!(combat.state, combat.player)
    visible = zones.hand ++ zones.discard ++ zones.exhaust ++ zones.playing ++ zones.powers

    %{
      state: State.observe(combat.state),
      phase: combat.phase,
      turn: combat.turn,
      player: combat.player,
      enemy_order: combat.enemy_order,
      cards:
        Map.new(visible, fn copy ->
          {copy, Spire.Card.mechanics(Catalog.card!(combat.catalog, copy))}
        end),
      enemy_rules:
        Map.new(combat.enemy_rules, fn {id, rule} -> {id, Program.mechanics(rule)} end),
      remaining_enemies: combat.remaining_enemies,
      acting_enemy: combat.acting_enemy,
      legal_actions: legal_actions(combat)
    }
  end

  defp act(combat, {:play, %Action{} = action}, mode) do
    result =
      if mode == :execute,
        do: CardPlay.play(combat.state, combat.catalog, combat.player, action),
        else: CardPlay.preview_transition(combat.state, combat.catalog, combat.player, action)

    wrap(combat, result)
  end

  defp act(combat, {:reaction, id}, mode) do
    result =
      if mode == :execute,
        do: Reactions.resolve(combat.state, id, combat: true),
        else: Reactions.preview_transition(combat.state, id, combat: true)

    wrap(combat, result)
  end

  defp act(combat, :end_turn, _mode) do
    state =
      Reactions.record(
        combat.state,
        Event.new(:turn_end, combat.player, Quantity.literal(:count, 1))
      )

    {%{combat | state: state, phase: :discard}, [%{op: :end_turn, turn: combat.turn}]}
  end

  defp act(combat, {:discard, copy}, _mode) do
    zones = State.zones!(combat.state, combat.player)

    state =
      State.put_zones(combat.state, combat.player, %{
        zones
        | hand: List.delete(zones.hand, copy),
          discard: zones.discard ++ [copy]
      })

    state =
      Reactions.record(
        state,
        Event.new(:card_discarded, combat.player, Quantity.literal(:count, 1), copy)
      )

    {%{combat | state: state}, [%{op: :discard, card: copy}]}
  end

  defp settle(combat, trace, mode) do
    cond do
      State.outcome(combat.state) != :ongoing ->
        {%{combat | phase: State.outcome(combat.state)}, trace}

      combat.state.reactions.pending != [] ->
        {combat, trace}

      combat.phase == :play ->
        {combat, trace}

      combat.phase == :discard and State.zones!(combat.state, combat.player).hand != [] ->
        {combat, trace}

      true ->
        advance(combat, trace, mode)
    end
  end

  defp advance(%{phase: :setup} = combat, trace, mode) do
    zones = State.zones!(combat.state, combat.player)
    # Initial setup shuffles the supplied deck once; no draw-order preview is exposed.
    if mode == :preview and length(zones.draw) > 1 do
      {:chance, combat, trace, %{op: :shuffle, target: combat.player}}
    else
      {draw, rng} = RNG.shuffle(combat.state.rng, zones.draw)
      state = State.put_zones(%{combat.state | rng: rng}, combat.player, %{zones | draw: draw})
      settle(%{combat | state: state, phase: :start_turn}, trace ++ [%{op: :combat_setup}], mode)
    end
  end

  defp advance(%{phase: :start_turn} = combat, trace, mode) do
    state = Reactions.reset_turn(combat.state)
    actor = State.actor!(state, combat.player)
    next_actor = %{actor | energy: combat.energy_per_turn, block: 0}
    state = State.put_actor(%{state | die: %Die{}}, combat.player, next_actor)
    zones = State.zones!(state, combat.player)
    state = State.put_zones(state, combat.player, %{zones | draw_blocked: false})

    reset = %{
      op: :turn_reset,
      player: combat.player,
      before: Map.from_struct(actor),
      after: Map.from_struct(next_actor)
    }

    combat = %{combat | state: state, turn: combat.turn + 1, phase: :roll}
    draw = Effect.draw(combat.player, Quantity.literal(:count, combat.hand_size))

    result =
      if mode == :preview and Resolver.uncertain?(state, draw),
        do: {:chance, state, [], Effect.mechanics(draw)},
        else:
          (fn ->
             {state, result} = Resolver.resolve(state, draw)
             {state, [result]}
           end).()

    continue(combat, result, trace ++ [reset], mode)
  end

  defp advance(%{phase: :start_window} = combat, trace, mode) do
    events =
      [
        Event.new(:turn_start, combat.player, Quantity.literal(:count, 1)),
        Event.new(:die_locked, combat.player, Quantity.literal(:die_face, combat.state.die.face))
      ] ++
        if combat.turn == 1,
          do: [Event.new(:combat_start, combat.player, Quantity.literal(:count, 1))],
          else: []

    state = Reactions.record_window(combat.state, events)
    settle(%{combat | state: state, phase: :play}, trace, mode)
  end

  defp advance(%{phase: :roll} = combat, trace, mode) do
    effect = Effect.roll_die(combat.player)

    if mode == :preview do
      {:chance, combat, trace, Resolver.chance(effect)}
    else
      {state, result} = Resolver.resolve(combat.state, effect)
      settle(%{combat | state: state, phase: :die_lock}, trace ++ [result], mode)
    end
  end

  defp advance(%{phase: :die_lock} = combat, trace, mode) do
    state = %{combat.state | die: Die.lock(combat.state.die)}

    settle(
      %{combat | state: state, phase: :start_window},
      trace ++ [%{op: :die_locked, face: state.die.face}],
      mode
    )
  end

  defp advance(%{phase: :discard} = combat, trace, mode) do
    settle(%{combat | phase: :enemy_reset}, trace, mode)
  end

  defp advance(%{phase: :enemy_reset} = combat, trace, mode) do
    {state, reset_trace} =
      Enum.reduce(combat.enemy_order, {combat.state, []}, fn id, {state, results} ->
        {state, result} =
          Resolver.resolve(state, Effect.lose_block(id, Quantity.resource(id, :block)))

        {state, results ++ [result]}
      end)

    settle(
      %{combat | state: state, phase: :enemy_next, remaining_enemies: combat.enemy_order},
      trace ++ reset_trace,
      mode
    )
  end

  defp advance(%{phase: :enemy_next, remaining_enemies: []} = combat, trace, mode),
    do: settle(%{combat | phase: :start_turn, acting_enemy: nil}, trace, mode)

  defp advance(%{phase: :enemy_next, remaining_enemies: [id | rest]} = combat, trace, mode) do
    combat = %{combat | remaining_enemies: rest, acting_enemy: id, phase: :enemy_body}

    combat =
      if State.actor!(combat.state, id).hp > 0,
        do: %{
          combat
          | state:
              Reactions.record(
                combat.state,
                Event.new(:enemy_turn_start, id, Quantity.literal(:count, 1))
              )
        },
        else: combat

    settle(combat, trace, mode)
  end

  defp advance(%{phase: :enemy_body} = combat, trace, mode) do
    if State.actor!(combat.state, combat.acting_enemy).hp == 0 do
      settle(%{combat | phase: :enemy_next}, trace, mode)
    else
      rule =
        Program.bind_targets(
          Map.fetch!(combat.enemy_rules, combat.acting_enemy),
          %{self: combat.acting_enemy, target: combat.player}
        )

      result =
        if mode == :execute,
          do: Program.run(combat.state, rule, combat: true),
          else: Program.preview_transition(combat.state, rule, combat: true)

      continue(%{combat | phase: :enemy_after}, result, trace, mode)
    end
  end

  defp advance(%{phase: :enemy_after} = combat, trace, mode) do
    state =
      if State.actor!(combat.state, combat.acting_enemy).hp > 0,
        do:
          Reactions.record(
            combat.state,
            Event.new(:enemy_turn_end, combat.acting_enemy, Quantity.literal(:count, 1))
          ),
        else: combat.state

    settle(%{combat | state: state, phase: :enemy_next}, trace, mode)
  end

  defp wrap(combat, {state, trace}), do: {%{combat | state: state}, trace}

  defp wrap(combat, {:chance, state, trace, effect}),
    do: {:chance, %{combat | state: state}, trace, effect}

  defp continue(combat, {state, results}, trace, mode),
    do: settle(%{combat | state: state}, trace ++ results, mode)

  defp continue(combat, {:chance, state, results, effect}, trace, _mode),
    do: {:chance, %{combat | state: state}, trace ++ results, effect}
end
