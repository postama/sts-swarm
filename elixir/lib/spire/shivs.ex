defmodule Spire.Shivs do
  @moduledoc "Player Shiv tokens, separate non-card Attacks and immediate overflow decisions."
  alias Spire.{
    Card,
    ChooseEnemy,
    PendingChoice,
    Power,
    Program,
    Quantity,
    State,
    Target,
    VirtualAttack
  }

  @capacity 5
  def capacity, do: @capacity

  @enforce_keys [:op, :owner]
  defstruct [
    :op,
    :owner,
    :count,
    :target,
    bonus_damage: %Quantity{unit: :damage, expression: {:literal, 0}}
  ]

  @type t :: %__MODULE__{}

  def gain(owner, %Quantity{unit: :count} = count), do: new(:gain_shivs, owner, count, nil)

  def overflow(owner, count) when is_integer(count) and count > 0,
    do: new(:shiv_overflow, owner, Quantity.literal(:count, count), nil)

  def use(owner, target, bonus \\ Quantity.literal(:damage, 0)),
    do: with_bonus(new(:use_shiv, owner, nil, target), bonus)

  def use_excess(owner, target, bonus \\ Quantity.literal(:damage, 0)),
    do: with_bonus(new(:use_excess_shiv, owner, nil, target), bonus)

  defp with_bonus(rule, %Quantity{unit: :damage} = bonus), do: %{rule | bonus_damage: bonus}
  defp with_bonus(_rule, _bonus), do: raise(ArgumentError, "Shiv bonus must be a damage quantity")

  defp new(op, owner, count, target) do
    unless Target.valid?(owner) and
             ((op in [:gain_shivs, :shiv_overflow] and is_nil(target)) or
                (op in [:use_shiv, :use_excess_shiv] and Target.valid?(target))),
           do: raise(ArgumentError, "invalid Shiv actor")

    %__MODULE__{op: op, owner: owner, count: count, target: target}
  end

  def bind_targets(rule, bindings),
    do: %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        target: if(rule.target, do: Target.bind(rule.target, bindings)),
        count: if(rule.count, do: Quantity.bind_targets(rule.count, bindings)),
        bonus_damage: Quantity.bind_targets(rule.bonus_damage, bindings)
    }

  def bind(rule, amount),
    do: %{
      rule
      | count: if(rule.count, do: Quantity.bind(rule.count, amount)),
        bonus_damage: Quantity.bind(rule.bonus_damage, amount)
    }

  def bind_context(rule, context),
    do: %{
      rule
      | count: if(rule.count, do: Quantity.bind_context(rule.count, context)),
        bonus_damage: Quantity.bind_context(rule.bonus_damage, context)
    }

  def mechanics(%{op: op} = rule) when op in [:gain_shivs, :shiv_overflow],
    do: %{
      op: op,
      owner: Target.mechanics(rule.owner),
      count: Quantity.mechanics(rule.count),
      capacity: Quantity.mechanics(Quantity.literal(:count, @capacity)),
      overflow: :attack_or_skip
    }

  def mechanics(rule),
    do: %{
      op: rule.op,
      owner: Target.mechanics(rule.owner),
      target: Target.mechanics(rule.target),
      bonus_damage: Quantity.mechanics(rule.bonus_damage),
      attack: Program.mechanics(attack(rule.owner, rule.target, rule.bonus_damage)),
      history: %{
        template:
          Card.mechanics(
            surrogate(
              "@shiv-token",
              Quantity.add(Quantity.literal(:damage, 1), rule.bonus_damage)
            )
          ),
        additional_snapshot_scope: :token_specific_hit_bonuses,
        source: :nonphysical,
        timing: :before_attack
      },
      tokens_spent:
        Quantity.mechanics(Quantity.literal(:count, if(rule.op == :use_shiv, do: 1, else: 0)))
    }

  def count(state, owner) do
    unless State.actor!(state, owner).role == :player,
      do: raise(ArgumentError, "only players hold Shivs")

    Map.fetch!(state.shivs, owner)
  end

  def put(state, owner, count) when is_integer(count) and count in 0..@capacity do
    _ = count(state, owner)
    %{state | shivs: Map.put(state.shivs, owner, count)}
  end

  def validate_state!(state) do
    players = for {id, actor} <- state.actors, actor.role == :player, do: id

    unless is_map(state.shivs) and Enum.sort(Map.keys(state.shivs)) == Enum.sort(players) and
             Enum.all?(state.shivs, fn {_, n} -> is_integer(n) and n in 0..@capacity end),
           do: raise(ArgumentError, "Shiv pools must cover players with counts from zero to five")

    state
  end

  def clear(state), do: %{state | shivs: Map.new(state.shivs, fn {owner, _} -> {owner, 0} end)}

  def targets(state, owner),
    do: ChooseEnemy.candidates(state, ChooseEnemy.new(owner, :enemy, Program.sequence([])))

  def expand(state, %{op: :gain_shivs} = rule, _catalog) do
    before = count(state, rule.owner)
    amount = Quantity.evaluate(rule.count, state)
    after_count = min(@capacity, before + amount)
    excess = max(0, before + amount - @capacity)
    next = put(state, rule.owner, after_count)
    body = if excess > 0, do: overflow(rule.owner, excess), else: Program.sequence([])

    {next, body,
     %{
       op: :gain_shivs,
       owner: rule.owner,
       requested: amount,
       before: before,
       after: after_count,
       overflow: excess
     }}
  end

  def expand(%State{pending_choice: nil} = state, %{op: :shiv_overflow} = rule, catalog) do
    unless count(state, rule.owner) == @capacity,
      do: raise(ArgumentError, "Shiv overflow requires full storage")

    candidates = targets(state, rule.owner)

    next =
      if candidates == [],
        do: state,
        else: %{
          state
          | pending_choice: %PendingChoice{
              spec: rule,
              minimum: 0,
              maximum: 1,
              candidates: candidates,
              catalog: catalog
            }
        }

    {next, Program.sequence([]),
     %{
       op: :shiv_overflow_requested,
       owner: rule.owner,
       count: Quantity.evaluate(rule.count, state),
       targets: candidates
     }}
  end

  def expand(state, %{op: op} = rule, catalog) when op in [:use_shiv, :use_excess_shiv] do
    unless rule.target in targets(state, rule.owner),
      do: raise(ArgumentError, "invalid Shiv target")

    before = count(state, rule.owner)
    if op == :use_shiv and before == 0, do: raise(ArgumentError, "no Shiv token to spend")
    next = if op == :use_shiv, do: put(state, rule.owner, before - 1), else: state

    # Preserve Python's boosted history definition pending the written-rule clarification.
    scoped_bonus =
      Power.hit_bonus(state, rule.owner, :shiv_token) -
        Power.hit_bonus(state, rule.owner, :ordinary)

    damage = 1 + Quantity.evaluate(rule.bonus_damage, state, catalog) + scoped_bonus
    history = surrogate("@shiv-token", Quantity.literal(:damage, damage))
    attack = %{attack(rule.owner, rule.target, rule.bonus_damage) | history: history}

    {next, attack,
     %{
       op: op,
       owner: rule.owner,
       target: rule.target,
       before: before,
       after: count(next, rule.owner)
     }}
  end

  def after_selection(rule, selected) do
    {:literal, amount} = rule.count.expression
    remaining = amount - 1

    attack =
      case selected do
        [] -> []
        [target] -> [use_excess(rule.owner, target)]
      end

    attack ++ if remaining > 0, do: [overflow(rule.owner, remaining)], else: []
  end

  @doc "Play separate zero-cost Shiv Attacks without gaining or spending Shiv tokens."
  def virtual_attacks(owner, %Quantity{unit: :count} = count) do
    target = Target.relative(:chosen_enemy)
    damage = Quantity.literal(:damage, 1)
    history = surrogate("BGShivSurrogate", damage)
    attack = VirtualAttack.new(owner, Program.hits(owner, [target], [damage]), history)
    choose = Spire.ChooseEnemy.new(owner, :enemy, attack)
    Program.repeat(count, Program.sequence([choose, Program.reaction_checkpoint()]))
  end

  @doc false
  def surrogate(key, %Quantity{unit: :damage} = damage, options \\ []) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [damage]),
      options ++
        [
          rarity: :special,
          target: :enemy,
          destination: :exhaust,
          tags: [:shiv],
          copyable: false,
          copyable_by_history: true
        ]
    )
  end

  defp attack(owner, target, bonus),
    do:
      VirtualAttack.new(
        owner,
        Program.hits(
          owner,
          [target],
          [Quantity.add(Quantity.literal(:damage, 1), bonus)],
          Quantity.literal(:count, 1),
          kind: :shiv_token
        )
      )
end
