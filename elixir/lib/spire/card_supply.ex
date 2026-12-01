defmodule Spire.CardSupply do
  @moduledoc "Moves existing matching physical supply cards to a player's printed destination."
  alias Spire.{Card, CardAbilities, CardMove, Catalog, Quantity, State, Target}
  @enforce_keys [:owner, :template, :count]
  defstruct [:owner, :template, :count, destination: :draw_top]
  @type t :: %__MODULE__{}

  def new(owner, %Card{} = template, %Quantity{unit: :count} = count, destination \\ :draw_top) do
    unless Target.valid?(owner) and destination in [:draw_top, :discard],
      do: raise(ArgumentError, "invalid supply recipient")

    _ = Catalog.validate_card!(template)
    %__MODULE__{owner: owner, template: template, count: count, destination: destination}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        rule.template,
        Quantity.bind_targets(rule.count, bindings),
        rule.destination
      )

  def bind(rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}
  def bind_context(rule, context), do: %{rule | count: Quantity.bind_context(rule.count, context)}

  @doc "Marks a physical Status copy whose current face is assigned when gained."
  def shared_status(%Card{kind: :status, ethereal: false} = card) do
    %{card | tags: Enum.sort(Enum.uniq([:shared_status_supply | card.tags]))}
  end

  def mechanics(rule),
    do: %{
      op: :gain_card_from_supply,
      owner: Target.mechanics(rule.owner),
      template: Card.mechanics(rule.template),
      count: Quantity.mechanics(rule.count),
      source: :shared_physical_supply,
      destination: rule.destination,
      matching:
        if(shared_face?(rule.template), do: :status_face_or_mechanics, else: :immutable_mechanics),
      insufficient_supply: :take_available
    }

  def resolve(state, rule, %Catalog{} = catalog) do
    unless State.actor!(state, rule.owner).role == :player,
      do: raise(ArgumentError, "supply recipient must be a player")

    amount = Quantity.evaluate(rule.count, state, catalog)
    unless is_integer(amount) and amount >= 0, do: raise(ArgumentError, "invalid supply count")
    template = Card.mechanics(rule.template)
    shared_face = shared_face?(rule.template)

    available =
      for {owner, zones} <- state.zones,
          State.actor!(state, owner).role == :player,
          copy <- zones.supply,
          card = Catalog.card!(catalog, state, copy),
          shared <- [
            shared_face and Map.has_key?(state.card_instances, copy) and
              :shared_status_supply in card.tags
          ],
          shared or Card.mechanics(card) == template,
          do: {owner, copy, shared}

    available = Enum.sort(available)

    unless length(Enum.uniq_by(available, &elem(&1, 1))) == length(available),
      do: raise(ArgumentError, "physical supply copies must be unique")

    selected = Enum.take(available, amount)
    destination = if rule.destination == :draw_top, do: :draw, else: :discard

    {next, movements} =
      Enum.reduce(selected, {state, []}, fn {holder, copy, shared}, {current, trace} ->
        current =
          if shared,
            do: put_in(current.card_instances[copy], shared_status(rule.template)),
            else: current

        current =
          if holder == rule.owner do
            current
          else
            donor = State.zones!(current, holder)
            recipient = State.zones!(current, rule.owner)

            current
            |> State.put_zones(holder, %{donor | supply: List.delete(donor.supply, copy)})
            |> State.put_zones(rule.owner, %{recipient | supply: recipient.supply ++ [copy]})
          end

        {current, movement} =
          CardMove.resolve(current, CardMove.new(rule.owner, copy, :supply, destination),
            catalog: catalog
          )

        {current, trace ++ [movement]}
      end)

    next = if selected == [], do: next, else: CardAbilities.sync(next, catalog, rule.owner)

    {next,
     %{
       op: :card_supply_gained,
       owner: rule.owner,
       count: Quantity.mechanics(Quantity.literal(:count, length(selected))),
       requested: Quantity.mechanics(Quantity.literal(:count, amount)),
       shortfall: Quantity.mechanics(Quantity.literal(:count, amount - length(selected))),
       available_before: Quantity.mechanics(Quantity.literal(:count, length(available))),
       copies: Enum.map(selected, &elem(&1, 1)),
       movements: movements
     }}
  end

  defp shared_face?(card),
    do: card.kind == :status and not card.ethereal and :board_game_status in card.tags
end
