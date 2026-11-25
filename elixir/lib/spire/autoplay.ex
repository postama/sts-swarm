defmodule Spire.Autoplay do
  @moduledoc "Free physical-card play from a public zone, with scoped body and normal cleanup."
  alias Spire.{
    Card,
    CardRef,
    CardMove,
    CardPlay,
    Catalog,
    ChooseEnemy,
    FinishCard,
    Power,
    Program,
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

  def expand(state, %{from: :draw} = rule, %Catalog{} = catalog) do
    unless State.actor!(state, rule.owner).role == :player and
             rule.card in State.zones!(state, rule.owner).draw,
           do: raise(ArgumentError, "searched free play requires an owned draw-pile copy")

    if State.outcome(state) == :ongoing do
      {staged, movement} =
        CardMove.resolve(state, CardMove.new(rule.owner, rule.card, :draw, :playing),
          catalog: catalog
        )

      {next, body, trace} = expand(staged, %{rule | from: :playing}, catalog)
      {next, body, [movement | trace]}
    else
      {state, Program.sequence([]),
       [%{op: :autoplay_skipped, card: rule.card, reason: :combat_finished}]}
    end
  end

  def expand(state, rule, %Catalog{} = catalog) do
    card = Catalog.card!(catalog, state, rule.card)
    zones = State.zones!(state, rule.owner)

    unless State.actor!(state, rule.owner).role == :player and
             rule.card in Map.fetch!(zones, rule.from),
           do: raise(ArgumentError, "free play requires an owned copy in its stated source zone")

    reason =
      cond do
        State.outcome(state) != :ongoing ->
          :combat_finished

        rule.copies > 0 and
            not Spire.CardFilter.evaluate(Spire.CardFilter.replay_eligible(), card) ->
          :ineligible

        not card.playable ->
          :unplayable

        Power.card_play_blocked?(state, rule.owner) ->
          :card_play_blocked

        not Card.play_condition_met?(card, state, catalog, rule.owner, rule.card) ->
          :hand_requirement

        true ->
          nil
      end

    enemies =
      state.actors
      |> Enum.filter(fn {_id, actor} -> actor.role == :enemy and actor.hp > 0 end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()

    cond do
      reason ->
        skip(state, rule, reason, card)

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
            fixed_zero: not is_struct(card.cost, Spire.CardCost)
          })

        force =
          rule.cleanup == :exhaust_after_play or
            (rule.cleanup == :exhaust_unless_power and card.kind != :power)

        cleanup = FinishCard.new(rule.owner, rule.card, card.kind, destination, force)

        {state, Program.sequence([body, cleanup]),
         budgets ++ [%{op: :card_started, card: rule.card, mode: :free}]}
    end
  end

  def expand(_state, _rule, _catalog),
    do: raise(ArgumentError, "free card play requires catalog context")

  defp skip(state, rule, reason, card) do
    destination = if reason == :unplayable, do: card.unplayable_destination, else: :discard

    body =
      if rule.on_skip == :discard and rule.from != destination and reason != :combat_finished,
        do: CardMove.new(rule.owner, rule.card, rule.from, destination),
        else: Program.sequence([])

    {state, body, [%{op: :autoplay_skipped, card: rule.card, reason: reason}]}
  end
end
