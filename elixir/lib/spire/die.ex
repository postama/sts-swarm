defmodule Spire.Die do
  @moduledoc "One shared six-sided round die, with explicit roll and lock boundaries."
  alias Spire.RNG
  defstruct initial: nil, face: nil, locked: false, pending: nil
  @type t :: %__MODULE__{initial: 1..6 | nil, face: 1..6 | nil, locked: boolean()}

  def roll(%RNG{} = rng) do
    {value, rng} = RNG.random(rng)
    face = trunc(value * 6) + 1
    {%__MODULE__{initial: face, face: face}, rng}
  end

  def lock(%__MODULE__{face: face, locked: false, pending: nil} = die) when face in 1..6,
    do: %{die | locked: true}

  def validate!(%__MODULE__{} = die) do
    unless is_boolean(die.locked) and
             (is_nil(die.pending) or
                (is_binary(die.pending) and not die.locked and die.face != die.initial)) and
             ((is_nil(die.initial) and is_nil(die.face) and not die.locked) or
                (die.initial in 1..6 and die.face in 1..6)) do
      raise ArgumentError, "invalid shared die state"
    end

    die
  end

  def observe(%__MODULE__{} = die), do: Map.from_struct(die)
  def outcomes, do: for(face <- 1..6, do: %{face: face, weight: 1, total_weight: 6})
end
