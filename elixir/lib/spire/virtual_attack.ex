defmodule Spire.VirtualAttack do
  @moduledoc "A non-card Attack: ordinary effects/hits, one Attack fact, no card or play-budget cost."
  alias Spire.{Event, Program, Quantity, Reactions, Target}
  @enforce_keys [:op, :owner]
  defstruct [:op, :owner, :body]
  @type t :: %__MODULE__{}

  def new(owner, body) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid virtual Attack owner")
    _ = Program.mechanics(body)
    %__MODULE__{op: :virtual_attack, owner: owner, body: body}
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
        Program.bind_targets(rule.body, Map.delete(bindings, :source_card))
      )

  def bind(%__MODULE__{op: :finish_virtual_attack} = rule, _amount), do: rule
  def bind(rule, amount), do: new(rule.owner, Program.bind(rule.body, amount))
  def bind_context(%__MODULE__{op: :finish_virtual_attack} = rule, _context), do: rule

  def bind_context(rule, context),
    do:
      new(
        rule.owner,
        Program.bind_context(
          rule.body,
          context |> Map.delete(:card_bonus_context) |> Map.put(:retained_last_turn, 0)
        )
      )

  def mechanics(%__MODULE__{op: :finish_virtual_attack} = rule),
    do: %{op: :finish_virtual_attack, owner: Target.mechanics(rule.owner)}

  def mechanics(rule),
    do: %{
      op: :virtual_attack,
      owner: Target.mechanics(rule.owner),
      body: Program.mechanics(rule.body),
      attack_plays: Quantity.mechanics(Quantity.literal(:count, 1)),
      card_plays: Quantity.mechanics(Quantity.literal(:count, 0)),
      spends_card_budget: false
    }

  def expand(rule) do
    body =
      rule.body
      |> Program.bind_targets(%{self: rule.owner})
      |> Program.bind_context(%{retained_last_turn: 0})

    Program.sequence([body, finish(rule.owner)])
  end

  def complete(state, rule) do
    state =
      Reactions.record(state, Event.new(:attack_played, rule.owner, Quantity.literal(:count, 1)))

    {state, %{op: :virtual_attack_finished, owner: rule.owner}}
  end
end
