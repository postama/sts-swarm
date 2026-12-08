defmodule Spire.Orbs do
  @moduledoc "Orb definitions and the public choices required to resolve them."
  alias Spire.{
    ChooseEnemy,
    ChooseOption,
    Effect,
    EnemySelection,
    OrbModifier,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger
  }

  @supply %{dark: 3, frost: 6, lightning: 6}
  @types [:dark, :frost, :lightning]
  @operations [
    :evoke_orb,
    :remove_orb,
    :orb_evoke,
    :channel_orb,
    :place_orb,
    :orb_passive,
    :gain_orb_slots,
    :remove_all_orbs,
    :recurse_orb,
    :repeat_orb_passive
  ]
  @enforce_keys [:op, :owner, :type, :count]
  defstruct [:op, :owner, :type, :count]

  @type t :: %__MODULE__{}
  def types, do: @types
  def operations, do: @operations

  def evoke(owner, count), do: new(:evoke_orb, owner, nil, count)

  def channel(owner, type, count \\ Quantity.literal(:count, 1)) do
    Program.repeat(count, new(:channel_orb, owner, type, Quantity.literal(:count, 1)))
  end

  @doc "Queues each end-of-turn Orb in the same timing window as the other abilities."
  def queue_passives(state, owner) do
    owner!(state, owner).orbs
    |> Enum.reject(&(&1 == :dark))
    |> Enum.reduce(state, fn type, current ->
      body = new(:orb_passive, owner, type, Quantity.literal(:count, 1))
      {next, _id} = Reactions.schedule(current, Trigger.new(:turn_end, body, actor: owner))
      next
    end)
  end

  def clear(state, owner) do
    replace_held(state, owner, owner!(state, owner), [])
  end

  def recurse(owner), do: new(:recurse_orb, owner, nil, Quantity.literal(:count, 1))

  def repeat_passive(owner, count), do: new(:repeat_orb_passive, owner, nil, count)

  def remove_all(owner), do: new(:remove_all_orbs, owner, nil, Quantity.literal(:count, 1))

  def evoke_all(owner) do
    Program.repeat(
      Quantity.resource(owner, :orb_count),
      evoke(owner, Quantity.literal(:count, 1))
    )
  end

  def gain_slots(owner, count), do: new(:gain_orb_slots, owner, nil, count)

  def setup(state, owner) do
    actor = owner!(state, owner)

    case actor.orb_board do
      :defect -> State.put_actor(state, owner, %{actor | orb_slots: 3, orbs: []})
      :prismatic -> State.put_actor(state, owner, %{actor | orb_slots: 2, orbs: []})
      nil -> state
    end
  end

  def finish(state, owner) do
    actor = owner!(state, owner)
    if actor.orb_board, do: setup(state, owner), else: clear(state, owner)
  end

  def new(op, owner, type, count) do
    unless op in @operations and Target.valid?(owner) and
             if(
               op in [
                 :evoke_orb,
                 :gain_orb_slots,
                 :remove_all_orbs,
                 :recurse_orb,
                 :repeat_orb_passive
               ],
               do: is_nil(type),
               else: type in @types
             ) and
             match?(%Quantity{unit: :count}, count),
           do: raise(ArgumentError, "invalid Orb rule")

    %__MODULE__{op: op, owner: owner, type: type, count: count}
  end

  def bind_targets(rule, bindings),
    do: %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        count: Quantity.bind_targets(rule.count, bindings)
    }

  def bind(rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}
  def bind_context(rule, context), do: %{rule | count: Quantity.bind_context(rule.count, context)}

  def mechanics(rule),
    do: %{
      op: rule.op,
      owner: Target.mechanics(rule.owner),
      orb: rule.type,
      count: Quantity.mechanics(rule.count)
    }

  def resolve(state, %{op: :recurse_orb, owner: owner}, _catalog) do
    body = select(state, owner, &Program.sequence([evoke_body(owner, &1, 1), channel(owner, &1)]))
    {state, [], body}
  end

  def resolve(state, %{op: :repeat_orb_passive, owner: owner, count: count}, catalog) do
    times = Quantity.evaluate(count, state, catalog)
    types = Enum.reject(owner!(state, owner).orbs, &(&1 == :dark))

    body =
      select_types(owner, types, fn type ->
        Program.repeat(
          Quantity.literal(:count, times),
          new(:orb_passive, owner, type, Quantity.literal(:count, 1))
        )
      end)

    {state, [], body}
  end

  def resolve(state, %{op: :remove_all_orbs, owner: owner}, _catalog) do
    removed = owner!(state, owner).orbs

    {clear(state, owner), [%{op: :remove_all_orbs, owner: owner, orbs: removed}],
     Program.sequence([])}
  end

  def resolve(state, %{op: :gain_orb_slots, owner: owner, count: count}, catalog) do
    actor = owner!(state, owner)
    slots = actor.orb_slots + Quantity.evaluate(count, state, catalog)
    next = State.put_actor(state, owner, %{actor | orb_slots: slots})

    {next, [%{op: :gain_orb_slots, owner: owner, from: actor.orb_slots, to: slots}],
     Program.sequence([])}
  end

  def resolve(state, %{op: :channel_orb, owner: owner, type: type}, _catalog) do
    actor = owner!(state, owner)
    place = new(:place_orb, owner, type, Quantity.literal(:count, 1))

    body =
      cond do
        actor.orb_slots == 0 ->
          Program.sequence([])

        length(actor.orbs) < actor.orb_slots ->
          if available?(state, type), do: place, else: Program.sequence([])

        true ->
          select(state, owner, &Program.sequence([evoke_body(owner, &1, 1), place]))
      end

    {state, [], body}
  end

  def resolve(state, %{op: :place_orb, owner: owner, type: type}, _catalog) do
    actor = owner!(state, owner)

    next =
      if length(actor.orbs) < actor.orb_slots and available?(state, type),
        do: State.put_actor(state, owner, %{actor | orbs: [type | actor.orbs]}),
        else: state

    {next, [%{op: :channel_orb, owner: owner, orb: type, placed: next != state}],
     Program.sequence([])}
  end

  def resolve(state, %{op: :evoke_orb, owner: owner, count: count}, catalog) do
    case Quantity.evaluate(count, state, catalog) do
      0 -> {state, [], Program.sequence([])}
      times -> {state, [], select(state, owner, &evoke_body(owner, &1, times))}
    end
  end

  def resolve(state, %{op: :remove_orb, owner: owner, type: type}, _catalog) do
    actor = owner!(state, owner)
    unless type in actor.orbs, do: raise(ArgumentError, "chosen Orb is absent")
    next = replace_held(state, owner, actor, List.delete(actor.orbs, type))
    {next, [%{op: :remove_orb, owner: owner, orb: type}], Program.sequence([])}
  end

  def resolve(state, %{op: :orb_evoke, owner: owner, type: type}, _catalog) do
    {state, [%{op: :orb_evoke, owner: owner, orb: type}], effect(state, owner, type, :evoke)}
  end

  def resolve(state, %{op: :orb_passive, owner: owner, type: type}, _catalog) do
    if type in owner!(state, owner).orbs,
      do:
        {state, [%{op: :orb_passive, owner: owner, orb: type}],
         effect(state, owner, type, :passive)},
      else: {state, [], Program.sequence([])}
  end

  # Pending passives represent individual held Orbs, even when types repeat.
  defp replace_held(state, owner, actor, orbs) do
    {pending, _remaining} =
      Enum.flat_map_reduce(state.reactions.pending, Enum.frequencies(orbs), fn
        %{body: %__MODULE__{op: :orb_passive, owner: ^owner, type: type}} = reaction, remaining ->
          case Map.get(remaining, type, 0) do
            0 -> {[], remaining}
            count -> {[reaction], Map.put(remaining, type, count - 1)}
          end

        reaction, remaining ->
          {[reaction], remaining}
      end)

    State.put_actor(%{state | reactions: %{state.reactions | pending: pending}}, owner, %{
      actor
      | orbs: orbs
    })
  end

  def supply, do: @supply

  def remaining(state, type) when type in @types do
    held = Enum.sum(for {_id, actor} <- state.actors, do: Enum.count(actor.orbs, &(&1 == type)))
    Map.fetch!(@supply, type) - held
  end

  def validate_state!(state) do
    unless Enum.all?(@types, &(remaining(state, &1) >= 0)),
      do: raise(ArgumentError, "Orb supply exceeded")

    state
  end

  @doc "Player-visible base effects and public supply used by the same evaluator."
  def observe(state) do
    %{
      supply:
        Map.new(
          @types,
          &{&1, %{capacity: Map.fetch!(@supply, &1), remaining: remaining(state, &1)}}
        ),
      effects:
        Map.new(@types, fn type ->
          owner = Target.relative(:self)

          {type,
           %{
             end_turn: if(type != :dark, do: base_effect_mechanics(owner, type, :passive)),
             evoke: base_effect_mechanics(owner, type, :evoke)
           }}
        end)
    }
  end

  defp base_effect_mechanics(owner, type, timing) do
    amount = base_amount(owner, type, timing)

    if type == :frost,
      do: Effect.mechanics(Effect.gain_block(owner, amount)),
      else: Effect.mechanics(Effect.damage_from(owner, Target.relative(:chosen_enemy), amount))
  end

  defp available?(state, type), do: remaining(state, type) > 0

  defp owner!(state, owner) do
    case State.actor!(state, owner) do
      %{role: :player} = actor -> actor
      _ -> raise ArgumentError, "Orb owners must be players"
    end
  end

  defp select(state, owner, body), do: select_types(owner, owner!(state, owner).orbs, body)

  defp select_types(owner, types, body) do
    case types |> Enum.uniq() |> Enum.sort() do
      [] -> Program.sequence([])
      [type] -> body.(type)
      types -> ChooseOption.new(owner, Enum.map(types, body))
    end
  end

  defp evoke_body(owner, type, times) do
    count = Quantity.literal(:count, 1)

    Program.sequence([
      new(:remove_orb, owner, type, count),
      Program.repeat(Quantity.literal(:count, times), new(:orb_evoke, owner, type, count))
    ])
  end

  defp effect(_state, _owner, :dark, :passive), do: Program.sequence([])

  defp effect(state, owner, type, timing) do
    modifiers = OrbModifier.applicable(state, owner, type, timing)
    base = base_amount(owner, type, timing)

    amount =
      modifiers
      |> OrbModifier.amount(base.unit, owner)
      |> Enum.sort()
      |> Enum.reduce(base, &Quantity.add/2)

    if type == :frost do
      Effect.gain_block(owner, amount)
    else
      damage(state, owner, amount, OrbModifier.row?(modifiers))
    end
  end

  defp base_amount(_owner, :frost, _timing), do: Quantity.literal(:block, 1)
  defp base_amount(_owner, :lightning, :evoke), do: Quantity.literal(:damage, 2)
  defp base_amount(_owner, :lightning, :passive), do: Quantity.literal(:damage, 1)

  defp base_amount(owner, :dark, :evoke) do
    power_count = Quantity.resource(owner, :power_count)
    Quantity.add(Quantity.literal(:damage, 3), Quantity.as(:damage, power_count))
  end

  defp damage(state, owner, amount, row) do
    chosen = Target.relative(:chosen_enemy)
    selection = if row, do: EnemySelection.row(chosen), else: chosen

    case EnemySelection.resolve(state, EnemySelection.all()) do
      [] ->
        Program.sequence([])

      [target] ->
        Effect.damage_from(owner, target, amount)

      _ ->
        ChooseEnemy.new(
          owner,
          if(row, do: :enemy_row, else: :enemy),
          Effect.damage_from(owner, selection, amount)
        )
    end
  end
end
