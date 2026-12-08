defmodule Spire.EnemyMove do
  @moduledoc "One structured enemy action and its timing/transition metadata."
  alias Spire.{Condition, Program}
  @enforce_keys [:body]
  defstruct [
    :body,
    :next_index,
    :facing,
    :sleep_until,
    faces: [],
    intent: %Program{op: :sequence, arguments: []},
    branches: [],
    acts_last: false
  ]

  @type t :: %__MODULE__{}

  def new(body, options \\ []) do
    move = struct!(__MODULE__, Keyword.put(options, :body, body))
    _ = Program.mechanics(body)
    _ = Program.mechanics(move.intent)
    if move.facing, do: Program.mechanics(move.facing)

    unless is_list(move.faces) and Enum.all?(move.faces, &(is_integer(&1) and &1 in 1..6)) and
             length(move.faces) == length(Enum.uniq(move.faces)) and is_boolean(move.acts_last) and
             (is_nil(move.sleep_until) or
                (is_struct(move.sleep_until, Condition) and move.body == Program.sequence([]))) and
             pointer?(move.next_index) and is_list(move.branches) and
             Enum.all?(move.branches, fn branch ->
               match?({%Condition{}, index} when is_integer(index) and index >= 0, branch)
             end) do
      raise ArgumentError, "invalid enemy move"
    end

    move
  end

  def mechanics(%__MODULE__{} = move) do
    %{
      body: Program.mechanics(move.body),
      faces: move.faces,
      intent: Program.mechanics(move.intent),
      facing: if(move.facing, do: Program.mechanics(move.facing)),
      sleep_until: if(move.sleep_until, do: Condition.mechanics(move.sleep_until)),
      next_index: move.next_index,
      acts_last: move.acts_last,
      branches:
        Enum.map(move.branches, fn {condition, index} ->
          %{condition: Condition.mechanics(condition), next_index: index}
        end)
    }
  end

  def idle_status(%__MODULE__{sleep_until: nil}, _state, _bindings), do: nil

  def idle_status(move, state, bindings) do
    if move.sleep_until |> Condition.bind_targets(bindings) |> Condition.evaluate(state),
      do: :stunned,
      else: :sleeping
  end

  defp pointer?(nil), do: true
  defp pointer?(index), do: is_integer(index) and index >= 0
end
