defmodule Spire.PendingChoice do
  @moduledoc "Serializable decision snapshot and ordered printed-text continuation."
  @enforce_keys [:spec, :minimum, :maximum, :candidates]
  defstruct [
    :spec,
    :minimum,
    :maximum,
    :candidates,
    continuation: [],
    completion: nil,
    catalog: nil,
    ethereal: false
  ]

  @type t :: %__MODULE__{}
end
