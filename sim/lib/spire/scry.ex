defmodule Spire.Scry do
  @moduledoc "Inspect a bounded draw-top window, discard any subset, preserve the remaining order."
  alias Spire.{
    CardMove,
    Catalog,
    Event,
    FinishScry,
    PendingChoice,
    Program,
    Quantity,
    Reactions,
    State,
    Target
  }

  @enforce_keys [:owner, :count]
  defstruct [:owner, :count]
  @type t :: %__MODULE__{owner: Target.t(), count: Quantity.t()}

  def new(owner, %Quantity{unit: :count} = count) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid Scry owner")
    %__MODULE__{owner: owner, count: count}
  end

  def bind_targets(rule, bindings),
    do: new(Target.bind(rule.owner, bindings), Quantity.bind_targets(rule.count, bindings))

  def bind(rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}
  def bind_context(rule, context), do: %{rule | count: Quantity.bind_context(rule.count, context)}

  def mechanics(rule),
    do: %{
      op: :scry,
      owner: Target.mechanics(rule.owner),
      count: Quantity.mechanics(rule.count),
      reshuffle: false,
      remainder_order: :preserve,
      discard_limit: :any_revealed
    }

  def candidates(state, rule),
    do:
      state
      |> State.zones!(rule.owner)
      |> Map.fetch!(:draw)
      |> Enum.reverse()
      |> Enum.take(Quantity.evaluate(rule.count, state))

  def uncertain?(state, rule) do
    zones = State.zones!(state, rule.owner)
    min(length(zones.draw), Quantity.evaluate(rule.count, state)) > length(zones.known_top)
  end

  def suspend(%State{pending_choice: nil} = state, rule, catalog) do
    cards = candidates(state, rule)

    if cards == [] do
      {state,
       %{op: :scry, owner: rule.owner, count: Quantity.evaluate(rule.count, state), cards: []}}
    else
      zones = State.zones!(state, rule.owner)
      known = if length(cards) > length(zones.known_top), do: cards, else: zones.known_top
      state = State.put_zones(state, rule.owner, %{zones | known_top: known})
      state = Reactions.record(state, Event.new(:scry, rule.owner, Quantity.literal(:count, 1)))

      pending = %PendingChoice{
        spec: rule,
        minimum: 0,
        maximum: length(cards),
        candidates: cards,
        catalog: catalog
      }

      {%{state | pending_choice: pending},
       %{op: :scry, owner: rule.owner, count: Quantity.evaluate(rule.count, state), cards: cards}}
    end
  end

  @doc "Moves the revealed subset in top-first order before queuing its shared discard facts."
  def discard(state, rule, cards) do
    {state, trace, events} =
      Enum.reduce(cards, {state, [], []}, fn copy, {state, trace, events} ->
        {next, result, facts} =
          CardMove.transition(state, CardMove.new(rule.owner, copy, :draw, :discard, :scry))

        {next, trace ++ [result], events ++ facts}
      end)

    state = if events == [], do: state, else: Reactions.record_window(state, events)
    {state, trace}
  end

  def prepare_discards(state, rule, cards, catalog) do
    inline? =
      is_struct(catalog, Catalog) and
        Enum.any?(
          cards,
          &(not is_nil(Catalog.card!(catalog, state, &1).on_scry_discard))
        )

    if inline? do
      zones = State.zones!(state, rule.owner)

      state =
        State.put_zones(state, rule.owner, %{
          zones
          | draw: zones.draw -- cards,
            known_draw: zones.known_draw -- cards,
            known_top: zones.known_top -- cards,
            scry: zones.scry ++ cards
        })

      rules =
        Enum.flat_map(cards, fn copy ->
          inline = Catalog.card!(catalog, state, copy).on_scry_discard

          if is_nil(inline),
            do: [FinishScry.new(rule.owner, [copy])],
            else: [
              inline
              |> Program.bind_targets(%{self: rule.owner, source_card: copy})
              |> Program.bind(Quantity.literal(:count, 1))
              |> Program.bind_context(%{retained_last_turn: 0, selection_count: length(cards)}),
              FinishScry.new(rule.owner, [copy])
            ]
        end)

      {state, rules ++ [FinishScry.new(rule.owner, cards)],
       [%{op: :scry_discards_staged, owner: rule.owner, cards: cards}]}
    else
      {state, trace} = discard(state, rule, cards)
      {state, [], trace}
    end
  end
end
