defmodule Spire.CardReplay do
  @moduledoc "A reserved original card body, resolved after independent free copies."
  alias Spire.{
    CardCopy,
    CardFilter,
    CardPlay,
    CardRef,
    Catalog,
    ChooseEnemy,
    Program,
    Quantity,
    State,
    Target
  }

  @enforce_keys [:owner, :card, :body, :x_energy, :retained_last_turn, :manual_play]
  defstruct [:owner, :card, :target, :body, :x_energy, :retained_last_turn, :manual_play]
  @type t :: %__MODULE__{}

  def new(owner, card, target, body, x_energy, retained_last_turn, manual_play) do
    unless Target.valid?(owner) and CardRef.valid?(card) and
             (is_nil(target) or Target.valid?(target)) and
             is_integer(x_energy) and x_energy >= 0 and retained_last_turn in [0, 1] and
             manual_play in [0, 1],
           do: raise(ArgumentError, "invalid reserved original play")

    _ = Program.mechanics(body)

    %__MODULE__{
      owner: owner,
      card: card,
      target: target,
      body: body,
      x_energy: x_energy,
      retained_last_turn: retained_last_turn,
      manual_play: manual_play
    }
  end

  def sequence(owner, card, target, body, context, copies)
      when is_integer(copies) and copies > 0 do
    copy =
      CardCopy.new(owner, card,
        x_energy: Quantity.literal(:energy, context.x_energy),
        retained_last_turn: Quantity.literal(:count, context.retained_last_turn)
      )

    each = Program.sequence([copy, Program.reaction_checkpoint()])

    original =
      new(
        owner,
        card,
        target,
        body,
        context.x_energy,
        context.retained_last_turn,
        context.manual_play
      )

    Program.sequence([Program.repeat(Quantity.literal(:count, copies), each), original])
  end

  # The deferred body's relative references belong to the original, not the caller.
  def bind_targets(rule, bindings),
    do: %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        card: CardRef.bind(rule.card, bindings),
        target: if(rule.target, do: Target.bind(rule.target, bindings), else: nil)
    }

  def bind(rule, amount), do: %{rule | body: Program.bind(rule.body, amount)}

  def mechanics(rule),
    do: %{
      op: :resume_original_card,
      owner: Target.mechanics(rule.owner),
      card: CardRef.mechanics(rule.card),
      target: if(rule.target, do: Target.mechanics(rule.target), else: nil),
      body: Program.mechanics(rule.body),
      x_energy: Quantity.mechanics(Quantity.literal(:energy, rule.x_energy)),
      retained_last_turn: Quantity.mechanics(Quantity.literal(:count, rule.retained_last_turn)),
      manual_play: Quantity.mechanics(Quantity.literal(:count, rule.manual_play))
    }

  def expand(state, rule, catalog) do
    card = Catalog.card!(catalog, state, rule.card)

    unless rule.card in State.zones!(state, rule.owner).playing,
      do: raise(ArgumentError, "reserved original must still be playing")

    enemies = for {id, actor} <- state.actors, actor.role == :enemy and actor.hp > 0, do: id
    enemies = Enum.sort(enemies)
    target = if rule.target in enemies, do: rule.target, else: nil

    if card.target == :enemy and is_nil(target) and length(enemies) > 1 do
      {state,
       ChooseEnemy.new(rule.owner, :enemy, %{rule | target: Target.relative(:chosen_enemy)}),
       [%{op: :original_target_requested, card: rule.card}]}
    else
      target = if card.target == :enemy, do: target || List.first(enemies), else: nil

      body =
        if card.target == :enemy and is_nil(target) do
          Program.sequence([])
        else
          context = %{
            x_energy: rule.x_energy,
            retained_last_turn: rule.retained_last_turn,
            manual_play: rule.manual_play,
            card_bonus_context: %{
              owner: rule.owner,
              traits: CardFilter.traits(card),
              fixed_zero: state.card_play_snapshots[rule.card].fixed_zero
            }
          }

          CardPlay.bind_body(rule.body, rule.owner, target, rule.card, context)
        end

      {state, body, [%{op: :original_resumed, card: rule.card, target: target}]}
    end
  end
end
