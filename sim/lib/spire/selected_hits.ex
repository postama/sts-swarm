defmodule Spire.SelectedHits do
  @moduledoc "A single Attack with separately chosen hit recipients and one final status cleanup."
  alias Spire.{ChooseEnemy, Hits, Program, Quantity, State, Target}
  @enforce_keys [:op, :source, :target, :amounts, :modifiers, :vulnerability]
  defstruct [:op, :source, :target, :amounts, :modifiers, :vulnerability, damage_totals: %{}]
  @type t :: %__MODULE__{}

  def new(source, target, amounts), do: restore(:selected_hits, source, target, amounts, nil, %{})

  @doc false
  def restore(op, source, target, amounts, modifiers, vulnerability, damage_totals \\ %{}) do
    valid_modifiers =
      is_map(modifiers) and
        Enum.sort(Map.keys(modifiers)) ==
          Enum.sort([:strength, :weak, :stance_bonus, :power_bonus]) and
        is_boolean(modifiers.weak) and
        Enum.all?(
          [:strength, :stance_bonus, :power_bonus],
          &(is_integer(modifiers[&1]) and modifiers[&1] >= 0)
        )

    unless op in [:selected_hits, :selected_hit, :finish_selected_hits] and Target.valid?(source) and
             ((op == :finish_selected_hits and target == nil and amounts == []) or
                (op != :finish_selected_hits and Target.valid?(target) and is_list(amounts) and
                   amounts != [] and Enum.all?(amounts, &match?(%Quantity{unit: :damage}, &1)))) and
             ((op == :selected_hits and modifiers == nil and vulnerability == %{}) or
                (op != :selected_hits and valid_modifiers)) and
             is_map(damage_totals) and
             Enum.all?(damage_totals, fn {id, value} ->
               is_map_key(vulnerability, id) and is_integer(value) and value > 0
             end) and
             is_map(vulnerability) and
             Enum.all?(vulnerability, fn {id, value} -> is_binary(id) and is_boolean(value) end),
           do: raise(ArgumentError, "invalid selected-hit group")

    %__MODULE__{
      op: op,
      source: source,
      target: target,
      amounts: amounts,
      modifiers: modifiers,
      vulnerability: vulnerability,
      damage_totals: damage_totals
    }
  end

  def bind_targets(rule, bindings),
    do: %{
      rule
      | source: Target.bind(rule.source, bindings),
        target: if(rule.target, do: Target.bind(rule.target, bindings), else: nil),
        amounts: Enum.map(rule.amounts, &Quantity.bind_targets(&1, bindings))
    }

  def bind(rule, amount),
    do: %{rule | amounts: Enum.map(rule.amounts, &Quantity.bind(&1, amount))}

  def bind_context(%{op: :selected_hits} = rule, context),
    do: %{
      rule
      | amounts: Program.bind_card_hit_amounts(rule.source, rule.amounts, :ordinary, context)
    }

  def bind_context(rule, context),
    do: %{rule | amounts: Enum.map(rule.amounts, &Quantity.bind_context(&1, context))}

  def mechanics(rule),
    do:
      %{
        op: rule.op,
        source: Target.mechanics(rule.source),
        target: if(rule.target, do: Target.mechanics(rule.target), else: nil),
        amounts: Enum.map(rule.amounts, &Quantity.mechanics/1),
        modifiers:
          if(rule.modifiers,
            do: %{
              strength: Quantity.mechanics(Quantity.literal(:strength, rule.modifiers.strength)),
              weak: rule.modifiers.weak,
              stance_bonus:
                Quantity.mechanics(Quantity.literal(:damage, rule.modifiers.stance_bonus)),
              power_bonus:
                Quantity.mechanics(Quantity.literal(:damage, rule.modifiers.power_bonus))
            },
            else: nil
          ),
        vulnerability: rule.vulnerability,
        cleanup: :once_per_attack
      }
      |> then(fn visible ->
        if map_size(rule.damage_totals) == 0,
          do: visible,
          else:
            Map.put(
              visible,
              :damage_totals,
              Map.new(rule.damage_totals, fn {target, hp} ->
                {target, Quantity.mechanics(Quantity.literal(:hp, hp))}
              end)
            )
      end)

  def start(state, rule, catalog) do
    unless State.actor!(state, rule.source).role == :player,
      do: raise(ArgumentError, "selected-hit choices belong to a player")

    amounts =
      Enum.map(rule.amounts, &Quantity.literal(:damage, Quantity.evaluate(&1, state, catalog)))

    restore(
      :selected_hit,
      rule.source,
      rule.target,
      amounts,
      Hits.capture_modifiers(state, rule.source),
      %{}
    )
  end

  def step(state, rule, options) do
    actor = State.actor!(state, rule.target)

    unless actor.role == :enemy and actor.hp > 0,
      do: raise(ArgumentError, "selected hit requires a living enemy")

    vulnerability = Map.put_new(rule.vulnerability, rule.target, actor.vulnerable > 0)
    [amount | rest] = rule.amounts

    {state, trace} =
      Hits.resolve(
        state,
        rule.source,
        [rule.target],
        [amount],
        Quantity.literal(:count, 1),
        Keyword.merge(options,
          cleanup: false,
          modifiers: rule.modifiers,
          vulnerability: vulnerability
        )
      )

    totals = Hits.damage_totals(trace, rule.damage_totals)

    finish =
      restore(:finish_selected_hits, rule.source, nil, [], rule.modifiers, vulnerability, totals)

    next =
      if rest == [] or State.outcome(state) != :ongoing do
        finish
      else
        step =
          restore(
            :selected_hit,
            rule.source,
            Target.relative(:chosen_enemy),
            rest,
            rule.modifiers,
            vulnerability,
            totals
          )

        ChooseEnemy.new(rule.source, :enemy, step, if_none: finish)
      end

    {state, trace, next}
  end

  def finish(state, rule) do
    {state, trace} =
      Hits.cleanup(
        state,
        rule.source,
        rule.modifiers.weak,
        rule.vulnerability,
        MapSet.new(Map.keys(rule.vulnerability))
      )

    {Hits.record_attack_damage(state, rule.source, rule.damage_totals), trace}
  end
end
