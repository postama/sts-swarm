defmodule Spire.Potion do
  @moduledoc "A single-use item with a shared combat program or lethal-loss response."
  alias Spire.{Program, Quantity, Target}

  @enforce_keys [:key]
  defstruct [:key, :body, :lethal_revival]

  def new(key, options) when is_binary(key) and byte_size(key) > 0 do
    potion = struct!(__MODULE__, Keyword.put(options, :key, key))

    case potion do
      %{body: nil, lethal_revival: %Quantity{unit: :hp}} ->
        potion

      %{body: body, lethal_revival: nil} when not is_nil(body) ->
        _ = Program.mechanics(body)
        potion

      _ ->
        raise ArgumentError, "a potion needs an activation program or a lethal-loss response"
    end
  end

  def mechanics(potion) do
    %{
      body: if(potion.body, do: Program.mechanics(potion.body)),
      lethal_revival: if(potion.lethal_revival, do: Quantity.mechanics(potion.lethal_revival))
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
