defmodule Spire.CardAttachment do
  @moduledoc "One physical card per combat-wide attachment definition, with a reserved copied-play link."
  alias Spire.{CardMove, CardRef, Power, Program, Quantity, Reactions, State, Target}
  @enforce_keys [:op, :owner, :card]
  defstruct [:op, :owner, :card, :target, :power, :damage]
  @type t :: %__MODULE__{}

  def new(owner, card, target, %Power{} = power, %Quantity{unit: :damage} = damage) do
    unless Target.valid?(owner) and CardRef.valid?(card) and Target.valid?(target),
      do: raise(ArgumentError, "invalid card attachment targets")

    validate_power!(power)

    %__MODULE__{
      op: :attach_card,
      owner: owner,
      card: card,
      target: target,
      power: power,
      damage: damage
    }
  end

  def release(owner, card) do
    unless Target.valid?(owner) and CardRef.valid?(card),
      do: raise(ArgumentError, "invalid attachment release")

    %__MODULE__{op: :release_card_attachment, owner: owner, card: card}
  end

  def bind_targets(%{op: :release_card_attachment} = rule, bindings),
    do: release(Target.bind(rule.owner, bindings), CardRef.bind(rule.card, bindings))

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        CardRef.bind(rule.card, bindings),
        Target.bind(rule.target, bindings),
        rule.power,
        Quantity.bind_targets(rule.damage, bindings)
      )

  def bind(%{op: :release_card_attachment} = rule, _amount), do: rule
  def bind(rule, amount), do: %{rule | damage: Quantity.bind(rule.damage, amount)}
  def bind_context(%{op: :release_card_attachment} = rule, _context), do: rule

  def bind_context(rule, context),
    do: %{rule | damage: Quantity.bind_context(rule.damage, context)}

  def mechanics(%{op: :release_card_attachment} = rule),
    do: %{
      op: :release_card_attachment,
      owner: Target.mechanics(rule.owner),
      card: CardRef.mechanics(rule.card),
      destination: :discard
    }

  def mechanics(rule),
    do: %{
      op: :attach_card,
      owner: Target.mechanics(rule.owner),
      card: CardRef.mechanics(rule.card),
      target: Target.mechanics(rule.target),
      power: Power.mechanics(rule.power),
      damage: Quantity.mechanics(rule.damage),
      uniqueness: :combat_per_definition,
      copy_marker: :physical_source,
      terminal_cleanup: :discard_without_damage
    }

  def resolve(state, %{op: :release_card_attachment} = rule),
    do: release_entry(state, rule.owner, rule.card)

  def resolve(state, rule) do
    root = physical_root(state, rule.card, [])

    {owner, zones} =
      Enum.find(state.zones, fn {_, zones} ->
        Enum.any?(CardMove.zones(), &(root in Map.fetch!(zones, &1)))
      end) || raise(ArgumentError, "attachment requires its physical source")

    unless State.actor!(state, rule.owner).role == :player and
             State.actor!(state, rule.target).role == :enemy,
           do: raise(ArgumentError, "attachments require a player and enemy")

    existing =
      Enum.any?(state.card_attachments, fn {_, entry} -> entry.power.key == rule.power.key end)

    cond do
      State.actor!(state, rule.target).hp == 0 ->
        {state, %{op: :attachment_skipped, reason: :defeated_target}}

      existing ->
        {state, %{op: :attachment_skipped, reason: :already_attached}}

      Map.has_key?(state.card_attachments, root) ->
        raise ArgumentError, "physical card already has an attachment"

      true ->
        damage = Quantity.evaluate(rule.damage, state)
        unless damage > 0, do: raise(ArgumentError, "attachment damage must be positive")
        active = Map.has_key?(state.card_play_snapshots, root)

        entry = %{
          id: state.next_card_attachment,
          owner: owner,
          target: rule.target,
          power: rule.power,
          damage: damage,
          phase: if(active, do: :reserved, else: :attached)
        }

        {state, movement} =
          if active do
            unless root in zones.playing,
              do: raise(ArgumentError, "attachment source still resolving outside playing")

            {state, nil}
          else
            from = Enum.find(CardMove.zones(), &(root in Map.fetch!(zones, &1)))
            CardMove.resolve(state, CardMove.new(owner, root, from, :attached))
          end

        state = %{
          state
          | card_attachments: Map.put(state.card_attachments, root, entry),
            next_card_attachment: entry.id + 1
        }

        {id, trigger} = installed(root, entry)
        state = Reactions.register(state, id, trigger)

        {state,
         %{
           op: :card_attached,
           card: root,
           owner: owner,
           target: rule.target,
           phase: entry.phase,
           movement: movement,
           damage: Quantity.mechanics(Quantity.literal(:damage, damage))
         }}
    end
  end

  # The physical original stays aside until its own play completes, including copied text.
  def finish(state, owner, card, definition) do
    case Map.get(state.card_attachments, card) do
      nil ->
        {state, definition}

      %{owner: ^owner} = entry ->
        definition =
          if Map.has_key?(definition, :force_destination),
            do: %{definition | force_destination: false},
            else: definition

        case entry.phase do
          :released ->
            {%{state | card_attachments: Map.delete(state.card_attachments, card)},
             %{definition | destination: :discard}}

          _ ->
            entry = %{entry | phase: :attached}

            {%{state | card_attachments: Map.put(state.card_attachments, card, entry)},
             %{definition | destination: :attached}}
        end

      _ ->
        raise ArgumentError, "attachment finish owner mismatch"
    end
  end

  defp release_entry(state, owner, card) do
    case Map.get(state.card_attachments, card) do
      nil ->
        {state, %{op: :attachment_already_released, card: card}}

      %{owner: ^owner} = entry ->
        {id, _} = installed(card, entry)
        state = Reactions.unregister(state, id)

        if Map.has_key?(state.card_play_snapshots, card) do
          next = %{
            state
            | card_attachments: Map.put(state.card_attachments, card, %{entry | phase: :released})
          }

          {next, %{op: :attachment_released_while_playing, card: card}}
        else
          next = %{state | card_attachments: Map.delete(state.card_attachments, card)}

          {next, movement} =
            CardMove.resolve(next, CardMove.new(owner, card, :attached, :discard))

          {next, %{op: :attachment_released, card: card, movement: movement}}
        end

      _ ->
        raise ArgumentError, "attachment release owner mismatch"
    end
  end

  def release_target(state, target) do
    state.card_attachments
    |> Enum.sort()
    |> Enum.flat_map(fn {card, entry} ->
      if entry.target == target and entry.phase != :released, do: [{entry.owner, card}], else: []
    end)
    |> Enum.map_reduce(state, fn {owner, card}, state ->
      {state, trace} = release_entry(state, owner, card)
      {trace, state}
    end)
    |> then(fn {trace, state} -> {state, trace} end)
  end

  def flush_terminal(state) do
    if State.outcome(state) == :won do
      Enum.reduce(state.card_attachments, state, fn {card, entry}, state ->
        if State.actor!(state, entry.target).hp == 0,
          do: elem(release_entry(state, entry.owner, card), 0),
          else: state
      end)
    else
      state
    end
  end

  defp physical_root(state, copy, visited) do
    if copy in visited, do: raise(ArgumentError, "cyclic copied-card source")

    case Map.get(state.card_copies, copy) do
      nil -> copy
      entry -> physical_root(state, entry.source, [copy | visited])
    end
  end

  defp installed(card, entry) do
    [trigger] = entry.power.triggers
    trigger = Power.bind(trigger, entry.target, entry.damage, %{source_player: entry.owner})
    body = Program.sequence([trigger.body, release(entry.owner, card)])
    {"@attachment/" <> Integer.to_string(entry.id), %{trigger | body: body, max_per_combat: 1}}
  end

  defp validate_power!(power) do
    options = power |> Map.from_struct() |> Map.drop([:key, :triggers]) |> Map.to_list()

    unless Power.new(power.key, power.triggers, options) == power,
      do: raise(ArgumentError, "attachment Power must be normalized")

    unless match?(
             [%Spire.Trigger{event: :actor_defeated, actor: {:binding, :self}}],
             power.triggers
           ) and
             power.active == nil and power.duration == :combat and power.card_rules == [] and
             power.card_bonuses == [] and
             power.hit_bonuses == [] and power.card_block_bonus == nil and
             power.hp_loss_cap == nil and
             power.restriction == nil and power.reset_retention == [] and
             not power.skip_end_turn_discard and is_nil(power.lethal_revival),
           do:
             raise(
               ArgumentError,
               "attachment needs one owner-scoped defeat ability without passive rules"
             )

    :ok
  end

  def observe(state),
    do:
      Map.new(state.card_attachments, fn {card, entry} ->
        {card,
         %{
           id: entry.id,
           owner: entry.owner,
           target: entry.target,
           phase: entry.phase,
           power: Power.mechanics(entry.power),
           damage: Quantity.mechanics(Quantity.literal(:damage, entry.damage))
         }}
      end)

  def validate_state!(state) do
    unless is_map(state.card_attachments) and is_integer(state.next_card_attachment) and
             state.next_card_attachment > 0,
           do: raise(ArgumentError, "invalid card attachment storage")

    for {card, entry} <- state.card_attachments do
      unless is_binary(card) and
               Enum.sort(Map.keys(entry)) == [:damage, :id, :owner, :phase, :power, :target] and
               is_integer(entry.id) and entry.id > 0 and entry.id < state.next_card_attachment and
               is_integer(entry.damage) and entry.damage > 0 and
               State.actor!(state, entry.owner).role == :player and
               State.actor!(state, entry.target).role == :enemy and
               entry.phase in [:reserved, :attached, :released],
             do: raise(ArgumentError, "invalid card attachment entry")

      validate_power!(entry.power)
      zones = State.zones!(state, entry.owner)

      unless if(entry.phase == :attached,
               do: card in zones.attached,
               else: card in zones.playing and Map.has_key?(state.card_play_snapshots, card)
             ),
             do: raise(ArgumentError, "attachment physical location disagrees")
    end

    entries = Map.values(state.card_attachments)

    for {owner, zones} <- state.zones, card <- zones.attached do
      unless match?(%{owner: ^owner, phase: :attached}, Map.get(state.card_attachments, card)),
        do: raise(ArgumentError, "attached physical card has no marker")
    end

    unless length(Enum.uniq_by(entries, & &1.id)) == length(entries) and
             length(Enum.uniq_by(entries, & &1.power.key)) == length(entries),
           do: raise(ArgumentError, "attachment IDs and combat-wide definitions must be unique")

    expected =
      for {card, entry} <- state.card_attachments,
          entry.phase != :released,
          into: %{},
          do: installed(card, entry)

    actual =
      Map.filter(state.reactions.triggers, fn {id, _} ->
        String.starts_with?(id, "@attachment/")
      end)

    unless expected == actual,
      do: raise(ArgumentError, "attachment abilities disagree with physical markers")

    state
  end
end
