defmodule Spire.Relic do
  @moduledoc "An owned relic definition with shared combat abilities and optional die control."
  alias Spire.{Condition, DieControl, Power, PowerChange, Quantity, State, Target, Trigger}

  @enforce_keys [:key, :abilities]
  defstruct [:key, :abilities, :die_control, :orb_board, :stored_resource]

  def new(key, %Power{} = abilities, options \\ []) when is_binary(key) and byte_size(key) > 0 do
    relic = struct!(__MODULE__, Keyword.merge(options, key: key, abilities: abilities))

    unless (is_nil(relic.die_control) or is_struct(relic.die_control, DieControl)) and
             (is_nil(abilities.active) or abilities.active.event == :activate_item) and
             relic.orb_board in [nil, :prismatic] and
             relic.stored_resource in [nil, :shivs, :miracles],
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
      orb_board: relic.orb_board,
      stored_resource: stored_resource(relic.stored_resource),
      die_control: if(relic.die_control, do: DieControl.mechanics(relic.die_control))
    }
  end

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

  defp stored_resource(nil), do: nil
  defp stored_resource(:miracles), do: Spire.Miracles.rules()

  defp stored_resource(:shivs),
    do: %{resource: :shivs, capacity: Quantity.mechanics(Quantity.literal(:count, 5))}
end
