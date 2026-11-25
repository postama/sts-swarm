defmodule Spire.Relic do
  @moduledoc "An owned relic definition with shared combat abilities and optional die control."
  alias Spire.{DieControl, Power, PowerChange, Target, Trigger}

  @enforce_keys [:key, :abilities]
  defstruct [:key, :abilities, :die_control]

  def new(key, %Power{} = abilities, options \\ []) when is_binary(key) and byte_size(key) > 0 do
    relic = struct!(__MODULE__, Keyword.merge(options, key: key, abilities: abilities))

    unless (is_nil(relic.die_control) or is_struct(relic.die_control, DieControl)) and
             (is_nil(abilities.active) or abilities.active.event == :activate_item),
           do: raise(ArgumentError, "invalid relic combat abilities")

    relic
  end

  def active(body, options) do
    Trigger.new(:activate_item, body, Keyword.put_new(options, :actor, Target.relative(:self)))
  end

  def mechanics(relic) do
    %{
      abilities: Power.mechanics(relic.abilities),
      die_control: if(relic.die_control, do: DieControl.mechanics(relic.die_control))
    }
  end

  def install(state, owner, %__MODULE__{} = relic) do
    {state, _} = PowerChange.install_item(state, owner, :relic, relic.key, relic.abilities)

    if relic.die_control do
      id = PowerChange.item_key(:relic, relic.key)
      control = DieControl.bind_targets(relic.die_control, %{self: owner, target: owner})
      DieControl.register(state, id, control)
    else
      state
    end
  end
end
