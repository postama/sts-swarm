defmodule Spire.Action do
  @moduledoc "Explicit base card-play choice with stable physical-copy identity."
  @enforce_keys [:copy]
  defstruct [:copy, :target]
  @type t :: %__MODULE__{copy: String.t(), target: String.t() | nil}
  def play_card(copy, target \\ nil)
      when is_binary(copy) and (is_binary(target) or is_nil(target)),
      do: %__MODULE__{copy: copy, target: target}
end
