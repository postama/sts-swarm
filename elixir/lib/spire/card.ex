defmodule Spire.Card do
  @moduledoc "Immutable base card rules. Identity is excluded from mechanic representation."
  alias Spire.{CardCost, Condition, CardRef, Program, Quantity, Target, Trigger}
  @enforce_keys [:key, :cost, :kind, :body]
  defstruct [
    :key,
    :cost,
    :printed_cost,
    :kind,
    :body,
    :upgrade,
    :rarity,
    :character,
    :on_scry_discard,
    :on_draw,
    :on_master_deck_remove,
    target: :none,
    destination: :discard,
    playable: true,
    copyable: true,
    replayable: true,
    copyable_by_history: false,
    unplayable_destination: :discard,
    play_condition: %Condition{op: :all, arguments: []},
    retain: false,
    ethereal: false,
    exhaust_destination: :exhaust,
    intrinsic: [],
    tags: [],
    contains_strike: false,
    recoverable_from_exhaust: true,
    purgeable: true
  ]

  @type t :: %__MODULE__{}

  def new(key, cost, kind, body, options \\ [])

  def new(key, %Quantity{unit: :energy} = cost, kind, body, options) when is_binary(key),
    do: build(key, cost, kind, body, options)

  def new(key, %CardCost{} = cost, kind, body, options) when is_binary(key),
    do: build(key, cost, kind, body, options)

  defp build(key, cost, kind, body, options) do
    printed =
      case cost do
        %Quantity{expression: {:literal, _}} -> cost
        %CardCost{} -> cost
        _ -> nil
      end

    defaults = [printed_cost: printed] ++ if(kind == :power, do: [destination: :powers], else: [])

    card =
      struct!(
        __MODULE__,
        Keyword.merge(defaults ++ options, key: key, cost: cost, kind: kind, body: body)
      )

    unless valid_printed_cost?(card.printed_cost) and
             kind in [:attack, :skill, :power, :status, :curse] and card.target in [:none, :enemy] and
             card.destination in [:discard, :exhaust, :powers, :draw] and
             card.unplayable_destination in [:discard, :exhaust] and
             is_boolean(card.copyable) and is_boolean(card.replayable) and
             is_boolean(card.copyable_by_history) and
             is_boolean(card.playable) and is_struct(card.play_condition, Condition) and
             is_boolean(card.retain) and is_boolean(card.ethereal) and
             card.exhaust_destination in [:exhaust, :supply] and
             kind == :power == (card.destination == :powers) do
      raise ArgumentError, "invalid card definition"
    end

    unless card.rarity in [nil, :basic, :common, :uncommon, :rare, :special, :curse] and
             card.character in [nil, :ironclad, :silent, :defect, :watcher] and
             is_boolean(card.contains_strike) and
             is_boolean(card.recoverable_from_exhaust) and is_boolean(card.purgeable) and
             is_list(card.tags) and length(Enum.uniq(card.tags)) == length(card.tags) and
             Enum.all?(
               card.tags,
               &(&1 in [:starter_strike, :claw_2, :starter_defend, :board_game_status, :shiv])
             ) and
             (is_nil(card.upgrade) or
                (is_struct(card.upgrade, __MODULE__) and
                   card.upgrade.key != key and is_nil(card.upgrade.upgrade))) do
      raise ArgumentError, "invalid card metadata or upgrade"
    end

    bindings =
      if card.target == :enemy, do: %{self: "owner", target: "enemy"}, else: %{self: "owner"}

    unless is_nil(card.on_master_deck_remove) do
      _ =
        Program.bind_targets(
          card.on_master_deck_remove,
          Map.put(bindings, :source_card, "physical-card")
        )
    end

    Spire.DrawCallback.validate!(card.on_draw)

    if card.on_draw do
      _ = Program.bind_targets(card.on_draw, %{self: "owner", source_card: "physical-card"})
    end

    bindings = Map.put(bindings, :source_card, "physical-card")

    _ = Program.bind_targets(body, bindings)
    _ = CardCost.bind_targets(cost, bindings)

    _ =
      Condition.bind_targets(card.play_condition, %{self: "owner", source_card: "physical-card"})

    unless is_nil(card.on_scry_discard) do
      _ =
        Program.bind_targets(card.on_scry_discard, %{self: "owner", source_card: "physical-card"})

      _ = Program.bind(card.on_scry_discard, Quantity.literal(:count, 1))
    end

    unless is_list(card.intrinsic), do: raise(ArgumentError, "intrinsic abilities must be a list")

    intrinsic =
      Enum.map(card.intrinsic, fn
        %Trigger{} = trigger ->
          unless trigger.event in [
                   :card_drawn,
                   :card_exhausted,
                   :manual_card_discarded,
                   :card_turn_end,
                   :scry_discarded
                 ] and
                   trigger.actor in [nil, Target.relative(:self)] and
                   trigger.card in [nil, CardRef.relative(:source)],
                 do: raise(ArgumentError, "intrinsic abilities must watch their own copy")

          trigger = %{trigger | actor: Target.relative(:self), card: CardRef.relative(:source)}
          _ = Trigger.bind_targets(trigger, %{self: "owner", source_card: "physical-card"})
          trigger

        _ ->
          raise ArgumentError, "expected a typed intrinsic trigger"
      end)

    %{card | tags: Enum.sort(card.tags), intrinsic: intrinsic}
  end

  def mechanics(%__MODULE__{} = card) do
    %{
      cost: CardCost.mechanics(card.cost),
      printed_cost: if(card.printed_cost, do: CardCost.mechanics(card.printed_cost), else: nil),
      kind: card.kind,
      body: Program.mechanics(card.body),
      target: card.target,
      destination: card.destination,
      playable: card.playable,
      copyable: card.copyable,
      replayable: card.replayable,
      copyable_by_history: card.copyable_by_history,
      unplayable_destination: card.unplayable_destination,
      play_condition: Condition.mechanics(card.play_condition),
      retain: card.retain,
      ethereal: card.ethereal,
      exhaust_destination: card.exhaust_destination,
      intrinsic: Enum.map(card.intrinsic, &Trigger.mechanics/1),
      on_scry_discard:
        if(is_nil(card.on_scry_discard), do: nil, else: Program.mechanics(card.on_scry_discard)),
      on_draw: if(is_nil(card.on_draw), do: nil, else: Program.mechanics(card.on_draw)),
      rarity: card.rarity,
      character: card.character,
      tags: card.tags,
      contains_strike: card.contains_strike,
      recoverable_from_exhaust: card.recoverable_from_exhaust,
      purgeable: card.purgeable,
      on_master_deck_remove:
        if(card.on_master_deck_remove,
          do: Program.mechanics(card.on_master_deck_remove),
          else: nil
        ),
      upgrade: if(is_nil(card.upgrade), do: nil, else: mechanics(card.upgrade))
    }
  end

  @doc "Checks a structured condition against the current state before payment or movement."
  def play_condition_met?(card, state, catalog, owner, copy, context \\ %{}) do
    card.play_condition
    |> Condition.bind_targets(%{self: owner, source_card: copy})
    |> Condition.bind_play(
      Map.merge(
        %{
          retained_last_turn:
            if(copy in Spire.State.zones!(state, owner).retained, do: 1, else: 0),
          x_energy: 0,
          manual_play: 0
        },
        context
      )
    )
    |> Condition.evaluate(state, catalog)
  end

  def upgraded(%__MODULE__{upgrade: nil}), do: raise(ArgumentError, "card has no further upgrade")
  def upgraded(%__MODULE__{upgrade: upgrade}), do: upgrade

  defp valid_printed_cost?(nil), do: true

  defp valid_printed_cost?(%Quantity{unit: :energy, expression: {:literal, n}}),
    do: is_integer(n) and n >= 0

  defp valid_printed_cost?(%CardCost{
         waived: false,
         minimum: %Quantity{unit: :energy, expression: {:literal, n}}
       }),
       do: is_integer(n) and n >= 0

  defp valid_printed_cost?(_), do: false
end
