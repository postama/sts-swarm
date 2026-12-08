defmodule Spire.ChooseCards do
  @moduledoc "A bounded public-zone choice or unordered draw-pile search, binding selected copies."
  alias Spire.{CardFilter, CardMove, CardRef, Condition, Program, Quantity, Target}
  @enforce_keys [:owner, :zone, :minimum, :maximum, :body]
  defstruct [
    :owner,
    :zone,
    :minimum,
    :maximum,
    :body,
    filter: %CardFilter{op: :all, arguments: []},
    condition: %Condition{op: :all, arguments: []},
    timing: :ordered,
    order_by: :source,
    after_selection: %Program{op: :sequence, arguments: []}
  ]

  @type t :: %__MODULE__{}

  def new(
        owner,
        zone,
        %Quantity{unit: :count} = minimum,
        %Quantity{unit: :count} = maximum,
        body,
        options \\ []
      )
      when zone in [:hand, :draw, :discard, :exhaust] do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid choice owner")
    _ = Program.mechanics(body)
    filter = Keyword.get(options, :filter, CardFilter.all([]))
    condition = Keyword.get(options, :condition, Condition.all([]))

    unless is_struct(condition, Condition),
      do: raise(ArgumentError, "invalid card choice condition")

    timing = Keyword.get(options, :timing, :ordered)
    order_by = Keyword.get(options, :order_by, :source)

    unless order_by in [:source, :energy_desc],
      do: raise(ArgumentError, "invalid selected-copy ordering")

    after_selection = Keyword.get(options, :after_selection, Program.sequence([]))
    _ = Program.mechanics(after_selection)
    unless is_struct(filter, CardFilter), do: raise(ArgumentError, "invalid choice filter")

    unless timing in [:ordered, :simultaneous],
      do: raise(ArgumentError, "invalid selection timing")

    if zone == :draw and timing != :ordered,
      do: raise(ArgumentError, "draw searches require ordered selected-card effects")

    if timing == :simultaneous do
      unless is_struct(body, CardMove) and body.owner == owner and body.from == zone and
               body.card == CardRef.relative(:chosen) and body.to in [:discard, :exhaust],
             do:
               raise(
                 ArgumentError,
                 "simultaneous selection requires a shared public-zone card transfer"
               )
    end

    # Selecting at most one copy has no relative event ordering.
    timing = if maximum.expression == {:literal, 1}, do: :ordered, else: timing

    %__MODULE__{
      owner: owner,
      zone: zone,
      minimum: minimum,
      maximum: maximum,
      body: body,
      filter: filter,
      condition: condition,
      timing: timing,
      order_by: order_by,
      after_selection: after_selection
    }
  end

  def uncertain?(state, %{zone: :draw} = choice) do
    zones = Spire.State.zones!(state, choice.owner)
    Enum.any?(zones.draw, &(&1 not in zones.known_draw and &1 not in zones.known_top))
  end

  def uncertain?(_state, _choice), do: false

  def bind_targets(choice, bindings) do
    %{
      choice
      | owner: Target.bind(choice.owner, bindings),
        minimum: Quantity.bind_targets(choice.minimum, bindings),
        maximum: Quantity.bind_targets(choice.maximum, bindings),
        condition:
          Condition.bind_targets(
            choice.condition,
            Map.put(bindings, :chosen_card, CardRef.relative(:chosen))
          ),
        after_selection: Program.bind_targets(choice.after_selection, bindings),
        body:
          Program.bind_targets(
            choice.body,
            Map.put(bindings, :chosen_card, CardRef.relative(:chosen))
          )
    }
  end

  def bind(choice, amount),
    do: %{
      choice
      | minimum: Quantity.bind(choice.minimum, amount),
        maximum: Quantity.bind(choice.maximum, amount),
        condition: Condition.bind(choice.condition, amount),
        body: Program.bind(choice.body, amount),
        after_selection: Program.bind(choice.after_selection, amount)
    }

  def bind_context(choice, context),
    do: %{
      choice
      | minimum: Quantity.bind_context(choice.minimum, context),
        maximum: Quantity.bind_context(choice.maximum, context),
        condition: Condition.bind_context(choice.condition, context),
        body: Program.bind_context(choice.body, Map.delete(context, :selection_count)),
        after_selection:
          Program.bind_context(choice.after_selection, Map.delete(context, :selection_count))
    }

  def mechanics(choice),
    do: %{
      op: :choose_cards,
      owner: Target.mechanics(choice.owner),
      zone: choice.zone,
      minimum: Quantity.mechanics(choice.minimum),
      maximum: Quantity.mechanics(choice.maximum),
      body: Program.mechanics(choice.body),
      filter: CardFilter.mechanics(choice.filter),
      condition: Condition.mechanics(choice.condition),
      timing: choice.timing,
      order_by: choice.order_by,
      after_selection: Program.mechanics(choice.after_selection)
    }
end
