defmodule Spire.Potion do
  @moduledoc "A single-use item with a shared combat program or lethal-loss response."
  alias Spire.{DieControl, Program, Quantity, Target}

  @enforce_keys [:key]
  defstruct [:key, :body, :lethal_revival, :die_control, :price, outside_combat: false]

  def new(key, options) when is_binary(key) and byte_size(key) > 0 do
    potion = struct!(__MODULE__, Keyword.put(options, :key, key))

    unless is_boolean(potion.outside_combat) and
             (is_nil(potion.price) or match?(%Quantity{unit: :gold}, potion.price)),
           do: raise(ArgumentError, "invalid potion timing")

    case potion do
      %{
        body: nil,
        lethal_revival: %Quantity{unit: :hp, expression: {:literal, hp}},
        die_control: nil
      }
      when hp > 0 ->
        potion

      %{body: body, lethal_revival: nil, die_control: nil} when not is_nil(body) ->
        _ = Program.mechanics(body)
        potion

      %{body: nil, lethal_revival: nil, die_control: %DieControl{mode: :select}} ->
        potion

      _ ->
        raise ArgumentError,
              "a potion needs an activation program, a lethal-loss response, or a die selection"
    end
  end

  def mechanics(potion) do
    %{
      body: if(potion.body, do: Program.mechanics(potion.body)),
      outside_combat: potion.outside_combat,
      price: if(potion.price, do: Quantity.mechanics(potion.price)),
      lethal_revival: if(potion.lethal_revival, do: Quantity.mechanics(potion.lethal_revival)),
      die_control: if(potion.die_control, do: DieControl.mechanics(potion.die_control))
    }
  end

  def bind(potion, owner) do
    Program.bind_targets(potion.body, %{
      self: owner,
      target: owner,
      chosen_player: Target.relative(:chosen_player),
      chosen_enemy: Target.relative(:chosen_enemy)
    })
  end
end
