defmodule Spire.CardSupply do
  @moduledoc "Moves existing matching physical supply cards onto a player's draw pile."
  alias Spire.{Card, CardMove, Catalog, Quantity, State, Target}
  @enforce_keys [:owner, :template, :count]
  defstruct [:owner, :template, :count]
  @type t :: %__MODULE__{}

  def new(owner, %Card{} = template, %Quantity{unit: :count} = count) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid supply recipient")
    _ = Catalog.validate_card!(template)
    %__MODULE__{owner: owner, template: template, count: count}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        rule.template,
        Quantity.bind_targets(rule.count, bindings)
      )

  def bind(rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}
  def bind_context(rule, context), do: %{rule | count: Quantity.bind_context(rule.count, context)}

  def mechanics(rule),
    do: %{
      op: :gain_card_from_supply,
      owner: Target.mechanics(rule.owner),
      template: Card.mechanics(rule.template),
      count: Quantity.mechanics(rule.count),
      source: :shared_physical_supply,
      destination: :draw_top,
      matching: :immutable_mechanics,
      insufficient_supply: :unresolved
    }

  def resolve(state, rule, %Catalog{} = catalog) do
    unless State.actor!(state, rule.owner).role == :player,
      do: raise(ArgumentError, "supply recipient must be a player")

    amount = Quantity.evaluate(rule.count, state, catalog)
    unless is_integer(amount) and amount >= 0, do: raise(ArgumentError, "invalid supply count")
    template = Card.mechanics(rule.template)

    available =
      for {owner, zones} <- state.zones,
          State.actor!(state, owner).role == :player,
          copy <- zones.supply,
          Card.mechanics(Catalog.card!(catalog, state, copy)) == template,
          do: {owner, copy}

    available = Enum.sort(available)

    unless length(Enum.uniq_by(available, &elem(&1, 1))) == length(available),
      do: raise(ArgumentError, "physical supply copies must be unique")

    if length(available) < amount do
      raise ArgumentError,
            "unresolved written rule: insufficient physical card supply (requested #{amount}, available #{length(available)})"
    end

    selected = Enum.take(available, amount)

    {next, movements} =
      Enum.reduce(selected, {state, []}, fn {holder, copy}, {current, trace} ->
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
          CardMove.resolve(current, CardMove.new(rule.owner, copy, :supply, :draw),
            catalog: catalog
          )

        {current, trace ++ [movement]}
      end)

    {next,
     %{
       op: :card_supply_gained,
       owner: rule.owner,
       count: Quantity.mechanics(Quantity.literal(:count, amount)),
       available_before: Quantity.mechanics(Quantity.literal(:count, length(available))),
       copies: Enum.map(selected, &elem(&1, 1)),
       movements: movements
     }}
  end
end
