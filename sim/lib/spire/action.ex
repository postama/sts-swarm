defmodule Spire.Action do
  @moduledoc "Explicit base card-play choice with stable physical-copy identity."
  @enforce_keys [:copy]
  defstruct [:copy, :target, :x_energy]

  @type t :: %__MODULE__{
          copy: String.t(),
          target: String.t() | nil,
          x_energy: non_neg_integer() | nil
        }
  def play_card(copy, target \\ nil, x_energy \\ nil)
      when is_binary(copy) and (is_binary(target) or is_nil(target)) and
             (is_nil(x_energy) or (is_integer(x_energy) and x_energy >= 0)),
      do: %__MODULE__{copy: copy, target: target, x_energy: x_energy}
end
