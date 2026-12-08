defmodule Spire.VirtualAttack do
  @moduledoc "A non-card Attack: ordinary effects/hits, one Attack fact, no card or play-budget cost."
  alias Spire.{Card, CardHistory, Catalog, Event, Program, Quantity, Reactions, Target}
  @enforce_keys [:op, :owner]
  defstruct [:op, :owner, :body, :history]
  @type t :: %__MODULE__{}

  def new(owner, body, history \\ nil) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid virtual Attack owner")
    _ = Program.mechanics(body)

    unless is_nil(history) or (is_struct(history, Card) and history.kind == :attack),
      do: raise(ArgumentError, "virtual history must be an Attack definition")

    if history, do: Catalog.validate_card!(history)
    %__MODULE__{op: :virtual_attack, owner: owner, body: body, history: history}
  end

  def finish(owner) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid virtual Attack finish")
    %__MODULE__{op: :finish_virtual_attack, owner: owner}
  end

  def bind_targets(%__MODULE__{op: :finish_virtual_attack} = rule, bindings),
    do: finish(Target.bind(rule.owner, bindings))

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        Program.bind_targets(rule.body, Map.delete(bindings, :source_card)),
        rule.history
      )

  def bind(%__MODULE__{op: :finish_virtual_attack} = rule, _amount), do: rule
  def bind(rule, amount), do: new(rule.owner, Program.bind(rule.body, amount), rule.history)
  def bind_context(%__MODULE__{op: :finish_virtual_attack} = rule, _context), do: rule

  def bind_context(rule, context),
    do:
      new(
        rule.owner,
        Program.bind_context(
          rule.body,
          context |> Map.delete(:card_bonus_context) |> Map.put(:retained_last_turn, 0)
        ),
        rule.history
      )

  def mechanics(%__MODULE__{op: :finish_virtual_attack} = rule),
    do: %{op: :finish_virtual_attack, owner: Target.mechanics(rule.owner)}

  def mechanics(rule),
    do: %{
      op: :virtual_attack,
      owner: Target.mechanics(rule.owner),
      body: Program.mechanics(rule.body),
      history: if(rule.history, do: Card.mechanics(rule.history), else: nil),
      attack_plays: Quantity.mechanics(Quantity.literal(:count, 1)),
      card_plays: Quantity.mechanics(Quantity.literal(:count, 0)),
      spends_card_budget: false
    }

  def start(state, rule) do
    state =
      if rule.history,
        do:
          CardHistory.record(state, rule.owner, nil, rule.history, 0, fixed_zero?(rule.history)),
        else: state

    {Spire.AttackPlay.enter(state, rule.owner, nil, :attack), expand(rule)}
  end

  def expand(rule) do
    context = %{retained_last_turn: 0}

    context =
      if rule.history do
        Map.put(context, :card_bonus_context, %{
          owner: rule.owner,
          traits: Spire.CardFilter.traits(rule.history),
          fixed_zero: fixed_zero?(rule.history)
        })
      else
        context
      end

    body =
      rule.body
      |> Program.bind_targets(%{self: rule.owner})
      |> Program.bind_context(context)

    Program.sequence([body, finish(rule.owner)])
  end

  defp fixed_zero?(card),
    do: match?(%Quantity{unit: :energy, expression: {:literal, 0}}, card.cost)

  def complete(state, rule) do
    state =
      state
      |> Spire.AttackPlay.leave(rule.owner, nil)
      |> Reactions.record(Event.new(:attack_played, rule.owner, Quantity.literal(:count, 1)))

    {state, %{op: :virtual_attack_finished, owner: rule.owner}}
  end
end
