defmodule Spire.EnemyTrack do
  @moduledoc "An enemy instance's completed action count, forced next position and selected move."
  defstruct turns_taken: 0, forced_index: nil, selection: nil
  @type t :: %__MODULE__{}
end
