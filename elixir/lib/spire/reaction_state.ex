defmodule Spire.ReactionState do
  @moduledoc "Serializable deferred-reaction state; definitions and usage have separate identities."
  defstruct triggers: %{},
            pending: [],
            turn_uses: %{},
            combat_uses: %{},
            next_id: 0,
            next_batch: 0,
            one_shots: [],
            next_schedule: 0

  @type t :: %__MODULE__{}
end
