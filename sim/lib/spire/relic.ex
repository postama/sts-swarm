defmodule Spire.Relic do
  @moduledoc "An owned relic definition with shared combat abilities and optional die control."
  alias Spire.{
    Condition,
    DieControl,
    Power,
    PowerChange,
    Quantity,
    RunItemHook,
    State,
    Target,
    Trigger
  }

  @enforce_keys [:key, :abilities]
  defstruct [
    :key,
    :abilities,
    :die_control,
    :orb_board,
    :stored_resource,
    :price,
    :charges,
    :consume_on,
    payment: false,
    run_hooks: [],
    inventory_marker: false
  ]

  def new(key, %Power{} = abilities, options \\ []) when is_binary(key) and byte_size(key) > 0 do
    relic = struct!(__MODULE__, Keyword.merge(options, key: key, abilities: abilities))

    unless (is_nil(relic.die_control) or is_struct(relic.die_control, DieControl)) and
             (is_nil(abilities.active) or abilities.active.event == :activate_item) and
             relic.orb_board in [nil, :prismatic] and
             relic.stored_resource in [nil, :shivs, :miracles] and
             (is_nil(relic.price) or match?(%Quantity{unit: :gold}, relic.price)) and
             (is_nil(relic.charges) or match?(%Quantity{unit: :count}, relic.charges)) and
             relic.consume_on in [nil, :equip, :manual, :depletion] and
             is_boolean(relic.payment) and is_boolean(relic.inventory_marker) and
             is_list(relic.run_hooks) and Enum.all?(relic.run_hooks, &is_struct(&1, RunItemHook)),
           do: raise(ArgumentError, "invalid relic combat abilities")

    relic
  end

  def active(body, options) do
    Trigger.new(:activate_item, body, Keyword.put_new(options, :actor, Target.relative(:self)))
  end

  @doc "Routes a locked face through the same conditions and reactions as other printed triggers."
  def die_trigger(owner, faces, body) when is_list(faces) and faces != [] do
    event_face = Quantity.event_amount(:die_face)

    condition =
      faces
      |> Enum.map(fn face when face in 1..6 ->
        Condition.compare(:eq, event_face, Quantity.literal(:die_face, face))
      end)
      |> Condition.any()

    Trigger.new(:die_locked, body, actor: owner, condition: condition)
  end

  def mechanics(relic) do
    %{
      abilities: Power.mechanics(relic.abilities),
      run_hooks: Enum.map(relic.run_hooks, &RunItemHook.mechanics/1),
      price: if(relic.price, do: Quantity.mechanics(relic.price)),
      charges: if(relic.charges, do: Quantity.mechanics(relic.charges)),
      consume_on: relic.consume_on,
      payment: relic.payment,
      inventory_marker: relic.inventory_marker,
      orb_board: relic.orb_board,
      stored_resource: stored_resource(relic.stored_resource),
      die_control: if(relic.die_control, do: DieControl.mechanics(relic.die_control))
    }
  end

  def install(state, _owner, %__MODULE__{inventory_marker: true}), do: state

  def install(state, owner, %__MODULE__{} = relic) do
    actor = State.actor!(state, owner)

    unless actor.role == :player, do: raise(ArgumentError, "only players can equip relics")

    state =
      if relic.orb_board && is_nil(actor.orb_board),
        do: State.put_actor(state, owner, %{actor | orb_board: relic.orb_board, orb_slots: 2}),
        else: state

    {state, _} = PowerChange.install_item(state, owner, :relic, relic.key, relic.abilities)

    if relic.die_control do
      id = PowerChange.item_key(:relic, relic.key)
      control = DieControl.bind_targets(relic.die_control, %{self: owner, target: owner})
      DieControl.register(state, id, control)
    else
      state
    end
  end

  @doc "Detaches one owned source when it is traded or spent."
  def uninstall(state, owner, key) do
    source = PowerChange.item_key(:relic, key)

    case get_in(state.powers, [owner, source]) do
      nil ->
        state

      entry ->
        rule =
          PowerChange.new(
            :remove_power,
            owner,
            entry.definition,
            Quantity.literal(:count, entry.stacks)
          )

        {state, _} = PowerChange.resolve(state, rule)

        %{
          state
          | die_controls: Map.delete(state.die_controls, source),
            die_control_uses: Map.delete(state.die_control_uses, source)
        }
    end
  end

  defp stored_resource(nil), do: nil
  defp stored_resource(:miracles), do: Spire.Miracles.rules()

  defp stored_resource(:shivs),
    do: %{resource: :shivs, capacity: Quantity.mechanics(Quantity.literal(:count, 5))}
end
