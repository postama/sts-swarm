defmodule Spire.Autoplay do
  @moduledoc "Free physical-card play from a public zone, with scoped body and normal cleanup."
  alias Spire.{
    Card,
    CardCost,
    CardRef,
    CardMove,
    CardPlay,
    Catalog,
    ChooseEnemy,
    FinishCard,
    Power,
    Program,
    Quantity,
    State,
    Target
  }

  @sources [:hand, :draw, :discard, :exhaust, :scry, :playing]
  @enforce_keys [:owner, :card, :from]
  defstruct [:owner, :card, :from, :target, :body, cleanup: :normal, on_skip: :leave, copies: 0]
  @type t :: %__MODULE__{}

  @doc "Draws one physical card and immediately attempts its free play after mandatory callbacks."
  def draw_one(owner, options \\ []) do
    drawn = CardRef.relative(:drawn)
    play = new(owner, drawn, :hand, Keyword.put_new(options, :on_skip, :discard))
    held = Spire.Condition.card_in(owner, drawn, :hand)
    Spire.DrawBranch.new(owner, Spire.CardFilter.all([]), Program.conditional(held, play))
  end

  def new(owner, card, from, options \\ []) do
    rule = struct!(__MODULE__, Keyword.merge(options, owner: owner, card: card, from: from))

    unless Target.valid?(owner) and CardRef.valid?(card) and from in @sources and
             (is_nil(rule.target) or Target.valid?(rule.target)) and
             rule.cleanup in [:normal, :exhaust_unless_power, :exhaust_after_play] and
             is_integer(rule.copies) and rule.copies >= 0 and
             (rule.copies == 0 or is_nil(rule.body)) and
             rule.on_skip in [:leave, :discard],
           do: raise(ArgumentError, "invalid free card play")

    unless is_nil(rule.body), do: Program.mechanics(rule.body)
    rule
  end

  # The played body's actor/card bindings belong to the new play, not its caller.
  def bind_targets(rule, bindings),
    do: %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        card: CardRef.bind(rule.card, bindings),
        target: if(is_nil(rule.target), do: nil, else: Target.bind(rule.target, bindings))
    }

  def bind(rule, amount),
    do: %{rule | body: if(rule.body, do: Program.bind(rule.body, amount), else: nil)}

  def bind_context(rule, context),
    do: %{
      rule
      | body:
          if(rule.body,
            do: Program.bind_context(rule.body, Map.put(context, :defer_card_context, true)),
            else: nil
          )
    }

  def mechanics(rule),
    do: %{
      op: :autoplay_card,
      owner: Target.mechanics(rule.owner),
      card: CardRef.mechanics(rule.card),
      from: rule.from,
      target: if(rule.target, do: Target.mechanics(rule.target), else: nil),
      body: if(rule.body, do: Program.mechanics(rule.body), else: nil),
      energy_cost: :free,
      cleanup: rule.cleanup,
      copies: Spire.Quantity.mechanics(Spire.Quantity.literal(:count, rule.copies)),
      on_skip: rule.on_skip
    }

  def uncertain?(state, %{from: :draw} = rule) do
    zones = State.zones!(state, rule.owner)
    rule.card not in zones.known_top and rule.card not in zones.known_draw
  end

  def uncertain?(_state, _rule), do: false

  def expand(state, rule, %Catalog{} = catalog) do
    card = Catalog.card!(catalog, state, rule.card)
    zones = State.zones!(state, rule.owner)

    unless State.actor!(state, rule.owner).role == :player and
             rule.card in Map.fetch!(zones, rule.from),
           do: raise(ArgumentError, "free play requires an owned copy in its stated source zone")

    case skip_reason(state, rule, card) do
      nil -> attempt(state, rule, card, catalog)
      reason -> skip(state, rule, reason, card)
    end
  end

  def expand(_state, _rule, _catalog),
    do: raise(ArgumentError, "free card play requires catalog context")

  defp skip_reason(state, rule, card) do
    cond do
      State.outcome(state) != :ongoing ->
        :combat_finished

      rule.copies > 0 and not Spire.CardFilter.evaluate(Spire.CardFilter.replay_eligible(), card) ->
        :ineligible

      not card.playable ->
        :unplayable

      Power.card_play_blocked?(state, rule.owner) ->
        :card_play_blocked

      true ->
        nil
    end
  end

  defp attempt(state, %{from: :draw} = rule, card, catalog) do
    # Effects that inspect the draw pile see it after the chosen copy was taken out.
    {staged, movement} =
      CardMove.resolve(state, CardMove.new(rule.owner, rule.card, :draw, :playing),
        catalog: catalog
      )

    case attempt(staged, %{rule | from: :playing}, card, catalog) do
      {_, _, [%{op: :autoplay_skipped, reason: reason}]} ->
        skip(state, rule, reason, card)

      {next, body, trace} ->
        {next, body, [movement | trace]}
    end
  end

  defp attempt(state, rule, card, catalog) do
    enemies =
      state.actors
      |> Enum.filter(fn {_id, actor} -> actor.role == :enemy and actor.hp > 0 end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()

    cond do
      not Card.play_condition_met?(card, state, catalog, rule.owner, rule.card) ->
        skip(state, rule, :hand_requirement, card)

      card.target == :enemy and is_nil(rule.target) and length(enemies) > 1 ->
        choice =
          ChooseEnemy.new(rule.owner, :enemy, %{rule | target: Target.relative(:chosen_enemy)})

        {state, choice, [%{op: :autoplay_target_requested, card: rule.card}]}

      card.target == :enemy and (rule.target || List.first(enemies)) not in enemies ->
        skip(state, rule, :target_unavailable, card)

      card.target == :none and not is_nil(rule.target) ->
        raise ArgumentError, "untargeted free play cannot select an enemy"

      true ->
        target = if(card.target == :enemy, do: rule.target || hd(enemies), else: nil)

        destination =
          if rule.cleanup == :exhaust_after_play or
               (rule.cleanup == :exhaust_unless_power and card.kind != :power),
             do: :exhaust,
             else: Spire.CardPlayRule.destination(state, rule.owner, card)

        {state, body, budgets} =
          CardPlay.begin(state, catalog, rule.owner, rule.card, rule.from, target, rule.body, %{
            forced_copies: rule.copies,
            fixed_zero: fixed_zero?(state, catalog, rule, card, target)
          })

        force =
          rule.cleanup == :exhaust_after_play or
            (rule.cleanup == :exhaust_unless_power and card.kind != :power)

        cleanup = FinishCard.new(rule.owner, rule.card, card.kind, destination, force)

        {state, Program.sequence([body, cleanup]),
         budgets ++ [%{op: :card_started, card: rule.card, mode: :free}]}
    end
  end

  defp fixed_zero?(state, catalog, rule, card, target) do
    cost =
      card.cost
      |> CardCost.bind_targets(%{self: rule.owner, target: target, source_card: rule.card})
      |> CardCost.bind_play(%{
        retained_last_turn:
          if(rule.card in State.zones!(state, rule.owner).retained, do: 1, else: 0),
        x_energy: 0,
        manual_play: 0
      })
      |> CardCost.effective(state, rule.owner, card, rule.card)

    is_struct(cost, Quantity) and Quantity.evaluate(cost, state, catalog) == 0
  end

  defp skip(state, rule, reason, card) do
    destination =
      cond do
        reason == :unplayable and rule.cleanup != :normal and card.kind != :power and
            card.exhaust_destination == :supply ->
          :exhaust

        reason == :unplayable ->
          card.unplayable_destination

        true ->
          :discard
      end

    body =
      if rule.on_skip == :discard and rule.from != destination and reason != :combat_finished,
        do: CardMove.new(rule.owner, rule.card, rule.from, destination),
        else: Program.sequence([])

    {state, body, [%{op: :autoplay_skipped, card: rule.card, reason: reason}]}
  end
end
