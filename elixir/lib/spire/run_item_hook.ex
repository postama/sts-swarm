defmodule Spire.RunItemHook do
  @moduledoc "Run timing for compositional relic resource effects and reward decisions."
  alias Spire.{Effect, PotionReward, Program, RunItemEffect}

  @events [:equip, :manual, :rest, :event_entered, :passive, :move, :after_relic_offers]
  def events, do: @events

  @enforce_keys [:event, :effects]
  defstruct [:event, :effects]

  def new(event, effects) when event in @events and is_list(effects) and effects != [] do
    unless Enum.all?(effects, fn effect ->
             is_struct(effect, RunItemEffect) or is_struct(effect, Effect) or
               is_struct(effect, PotionReward)
           end),
           do: raise(ArgumentError, "invalid run item effect")

    %__MODULE__{event: event, effects: effects}
  end

  def mechanics(hook) do
    %{
      event: hook.event,
      effects:
        Enum.map(hook.effects, fn
          %RunItemEffect{} = effect -> RunItemEffect.mechanics(effect)
          effect -> Program.mechanics(effect)
        end)
    }
  end
end
