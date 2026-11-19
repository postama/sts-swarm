defmodule Spire.Codec do
  @moduledoc "Versioned, canonical JSON for worker state and compositional rule exchange."
  alias Spire.{Actor, Condition, Effect, Program, Quantity, State, Zones}

  @effects [
    :damage,
    :gain_block,
    :lose_block,
    :lose_hp,
    :heal,
    :gain_energy,
    :lose_energy,
    :spend_energy,
    :draw
  ]
  @units [:damage, :hp, :block, :energy, :count]
  @resources [:hp, :max_hp, :block, :energy]
  @comparisons [:eq, :lt, :lte, :gt, :gte]
  @zone_fields [:draw, :hand, :discard, :exhaust, :playing, :powers, :draw_blocked]

  def encode_rule(rule), do: encode("rule", Program.mechanics(rule))

  def decode_rule(json), do: json |> envelope!("rule") |> rule!()

  @doc "Complete simulator state for trusted workers and replay tests, never a model observation."
  def encode_state(%State{} = state) do
    encode("state", %{
      actors: Map.new(state.actors, fn {id, actor} -> {id, Map.from_struct(actor)} end),
      rng: state.rng.state,
      zones: Map.new(state.zones, fn {id, zones} -> {id, Map.from_struct(zones)} end)
    })
  end

  def decode_state(json) do
    data = envelope!(json, "state")
    keys!(data, ["actors", "rng", "zones"])

    actors =
      Map.new(data["actors"], fn {id, fields} ->
        keys!(fields, ["role", "hp", "max_hp", "block", "energy"])

        actor =
          Actor.new(enum!(fields["role"], [:player, :enemy]), fields["hp"], fields["max_hp"],
            block: fields["block"],
            energy: fields["energy"]
          )

        {id, actor}
      end)

    seed = data["rng"]

    unless is_integer(seed) and seed >= 0 and seed < 18_446_744_073_709_551_616,
      do: raise(ArgumentError, "invalid RNG state")

    Enum.reduce(data["zones"], State.new(actors, seed), fn {id, fields}, state ->
      keys!(fields, Enum.map(@zone_fields, &Atom.to_string/1))
      zones = Zones.new(Enum.map(@zone_fields, &{&1, Map.fetch!(fields, Atom.to_string(&1))}))
      State.put_zones(state, id, zones)
    end)
  end

  defp encode(kind, payload) do
    %{schema_version: 1, kind: kind, payload: payload}
    |> data()
    |> canonical()
    |> IO.iodata_to_binary()
  end

  defp envelope!(json, kind) do
    document = :json.decode(json)
    keys!(document, ["schema_version", "kind", "payload"])

    unless document["schema_version"] == 1 and document["kind"] == kind,
      do: raise(ArgumentError, "unsupported schema version or document kind")

    document["payload"]
  end

  defp rule!(%{"op" => "sequence"} = node) do
    keys!(node, ["op", "effects"])
    Program.sequence(Enum.map(node["effects"], &rule!/1))
  end

  defp rule!(%{"op" => "conditional"} = node) do
    keys!(node, ["op", "condition", "yes", "no"])
    Program.conditional(condition!(node["condition"]), rule!(node["yes"]), rule!(node["no"]))
  end

  defp rule!(%{"op" => "repeat"} = node) do
    keys!(node, ["op", "count", "body"])
    Program.repeat(quantity!(node["count"]), rule!(node["body"]))
  end

  defp rule!(%{} = node) do
    keys!(node, ["op", "target", "amount"])
    op = enum!(node["op"], @effects)
    apply(Effect, op, [node["target"], quantity!(node["amount"])])
  end

  defp quantity!(%{"op" => "literal"} = node) do
    keys!(node, ["op", "unit", "value"])
    Quantity.literal(enum!(node["unit"], @units), node["value"])
  end

  defp quantity!(%{"op" => "resource"} = node) do
    keys!(node, ["op", "unit", "actor", "resource"])
    quantity = Quantity.resource(node["actor"], enum!(node["resource"], @resources))
    unit!(quantity, node["unit"])
  end

  defp quantity!(%{"op" => "as"} = node) do
    keys!(node, ["op", "unit", "input"])
    Quantity.as(enum!(node["unit"], @units), quantity!(node["input"]))
  end

  defp quantity!(%{"op" => "add"} = node) do
    keys!(node, ["op", "unit", "left", "right"])
    quantity = Quantity.add(quantity!(node["left"]), quantity!(node["right"]))
    unit!(quantity, node["unit"])
  end

  defp quantity!(%{"op" => "scale"} = node) do
    keys!(node, ["op", "unit", "input", "factor"])
    quantity = Quantity.scale(quantity!(node["input"]), node["factor"])
    unit!(quantity, node["unit"])
  end

  defp unit!(quantity, unit) do
    unless Atom.to_string(quantity.unit) == unit,
      do: raise(ArgumentError, "inconsistent quantity unit")

    quantity
  end

  defp condition!(node) do
    keys!(node, ["op", "arguments"])

    case enum!(node["op"], @comparisons ++ [:all, :any, :not]) do
      :all ->
        Condition.all(Enum.map(node["arguments"], &condition!/1))

      :any ->
        Condition.any(Enum.map(node["arguments"], &condition!/1))

      :not ->
        [condition] = node["arguments"]
        Condition.negate(condition!(condition))

      comparison ->
        [left, right] = node["arguments"]
        Condition.compare(comparison, quantity!(left), quantity!(right))
    end
  end

  defp enum!(value, allowed) do
    Enum.find(allowed, &(Atom.to_string(&1) == value)) ||
      raise ArgumentError, "unknown enum value"
  end

  defp keys!(map, keys) when is_map(map) do
    unless Enum.sort(Map.keys(map)) == Enum.sort(keys),
      do: raise(ArgumentError, "missing or unexpected fields")
  end

  defp data(value) when is_map(value),
    do:
      Map.new(value, fn {key, value} ->
        {if(is_atom(key), do: Atom.to_string(key), else: key), data(value)}
      end)

  defp data(value) when is_list(value), do: Enum.map(value, &data/1)
  defp data(value) when value in [true, false, nil], do: value
  defp data(value) when is_atom(value), do: Atom.to_string(value)
  defp data(value), do: value

  defp canonical(map) when is_map(map) do
    pairs =
      map
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map(fn {key, value} ->
        [:json.encode(key), ?:, canonical(value)]
      end)

    [?{, Enum.intersperse(pairs, ?,), ?}]
  end

  defp canonical(list) when is_list(list),
    do: [?[, Enum.intersperse(Enum.map(list, &canonical/1), ?,), ?]]

  defp canonical(nil), do: "null"
  defp canonical(value), do: :json.encode(value)
end
