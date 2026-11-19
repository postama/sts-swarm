defmodule Spire.State do
  @moduledoc "Immutable core state. Full combat phase and card-zone state is not yet ported."
  alias Spire.{Actor, RNG}
  @enforce_keys [:actors, :rng]
  defstruct [:actors, :rng]
  @type t :: %__MODULE__{actors: %{String.t() => Actor.t()}, rng: RNG.t()}

  def new(actors, seed \\ 0) when is_map(actors) do
    Enum.each(actors, fn {id, actor} ->
      unless is_binary(id), do: raise(ArgumentError, "actor IDs must be strings")
      Actor.validate!(actor)
    end)

    %__MODULE__{actors: actors, rng: RNG.new(seed)}
  end

  def actor!(%__MODULE__{actors: actors}, id), do: Map.fetch!(actors, id)

  def put_actor(%__MODULE__{} = state, id, actor) do
    _ = Map.fetch!(state.actors, id)
    %{state | actors: Map.put(state.actors, id, Actor.validate!(actor))}
  end

  @doc "Visible resource projection; never returns RNG. More observation fields follow their ports."
  def observe(%__MODULE__{actors: actors}) do
    %{actors: Map.new(actors, fn {id, actor} -> {id, Map.from_struct(actor)} end)}
  end
end
