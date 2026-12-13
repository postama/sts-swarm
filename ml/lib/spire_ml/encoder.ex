defmodule SpireML.Encoder do
  @moduledoc "Tensorizes public combat and run frames through `SpireML.Native`."

  alias SpireML.Native

  @index_inputs ~w(tokens token_owners entity_owners actor_entity_idx action_owners)

  @input_shapes %{
    "tokens" => {nil, 3},
    "token_numbers" => {nil, 21},
    "token_owners" => {nil, 1},
    "entity_owners" => {nil, nil},
    "entity_fields" => {nil, nil, 28},
    "entity_mask" => {nil, nil},
    "actor_entity_idx" => {nil, nil},
    "actor_mask" => {nil, nil},
    "action_owners" => {nil, nil},
    "action_scalars" => {nil, nil, 24},
    "action_joins" => {nil, nil, nil, 3},
    "actor_deltas" => {nil, nil, nil, 22},
    "actor_affected" => {nil, nil, nil},
    "legal_mask" => {nil, nil}
  }

  def input_shapes, do: @input_shapes
  def index_input?(name), do: name in @index_inputs

  def schema(kind) when kind in [:tactical, :strategic], do: Native.schema(kind)

  def batch(prepared, %{kind: kind}), do: Native.pack_batch(kind, prepared)

  def action_count(%{action_count: count}) when is_integer(count), do: count
end
