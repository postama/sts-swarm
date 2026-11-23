defmodule Spire.Zones do
  @moduledoc "Ordered physical card-copy IDs. The last draw-pile item is the top, matching Python."
  defstruct draw: [],
            hand: [],
            discard: [],
            exhaust: [],
            supply: [],
            playing: [],
            powers: [],
            scry: [],
            attached: [],
            draw_blocked: false,
            retained: [],
            retain_grants: [],
            free_grants: [],
            cost_discounts: %{},
            known_top: [],
            known_draw: []

  @type t :: %__MODULE__{}

  def new(options \\ []) do
    zones = struct!(__MODULE__, options)
    validate!(zones)
  end

  def validate!(%__MODULE__{} = zones) do
    unless is_map(zones.cost_discounts) and
             Enum.all?(zones.cost_discounts, fn {copy, amount} ->
               is_binary(copy) and copy in zones.hand and is_integer(amount) and amount > 0
             end),
           do:
             raise(
               ArgumentError,
               "cost discounts require held copies and positive Energy amounts"
             )

    piles = [
      zones.draw,
      zones.hand,
      zones.discard,
      zones.exhaust,
      zones.supply,
      zones.playing,
      zones.powers,
      zones.scry,
      zones.attached
    ]

    unless Enum.all?(piles, &is_list/1) and is_boolean(zones.draw_blocked) do
      raise ArgumentError, "invalid card zones"
    end

    ids = List.flatten(piles)

    unless Enum.all?(ids, &is_binary/1) and length(Enum.uniq(ids)) == length(ids) do
      raise ArgumentError, "card-copy IDs must be unique strings across all zones"
    end

    unless is_list(zones.retained) and length(Enum.uniq(zones.retained)) == length(zones.retained) and
             Enum.all?(zones.retained, &(&1 in zones.hand)),
           do: raise(ArgumentError, "retained markers must identify unique hand copies")

    unless is_list(zones.known_top) and
             zones.known_top == Enum.take(Enum.reverse(zones.draw), length(zones.known_top)),
           do: raise(ArgumentError, "known top cards must be the actual top-first draw prefix")

    unless is_list(zones.known_draw) and
             zones.known_draw == Enum.sort(Enum.uniq(zones.known_draw)) and
             Enum.all?(zones.known_draw, &(&1 in zones.draw)),
           do: raise(ArgumentError, "known draw contents must be a sorted subset without order")

    unless is_list(zones.retain_grants) and
             length(Enum.uniq(zones.retain_grants)) == length(zones.retain_grants) and
             Enum.all?(zones.retain_grants, &(&1 in zones.hand)),
           do: raise(ArgumentError, "Retain grants must identify unique hand copies")

    unless is_list(zones.free_grants) and
             length(Enum.uniq(zones.free_grants)) == length(zones.free_grants) and
             Enum.all?(zones.free_grants, &(&1 in zones.hand)),
           do: raise(ArgumentError, "free-cost grants must identify unique hand copies")

    %{
      zones
      | retained: Enum.sort(zones.retained),
        known_top:
          if(length(zones.draw) == 1 and hd(zones.draw) in zones.known_draw,
            do: zones.draw,
            else: zones.known_top
          ),
        retain_grants: Enum.sort(zones.retain_grants),
        free_grants: Enum.sort(zones.free_grants)
    }
  end

  @doc "Leaving hand clears per-copy retention memory before the copy enters another zone."
  def remove_hand(%__MODULE__{} = zones, copy) do
    unless copy in zones.hand, do: raise(ArgumentError, "card copy is not in hand")

    %{
      zones
      | hand: List.delete(zones.hand, copy),
        retained: List.delete(zones.retained, copy),
        free_grants: List.delete(zones.free_grants, copy),
        cost_discounts: Map.delete(zones.cost_discounts, copy),
        retain_grants: List.delete(zones.retain_grants, copy)
    }
  end

  def observe(%__MODULE__{} = zones) do
    %{
      draw_count: length(zones.draw),
      hand: zones.hand,
      discard: zones.discard,
      exhaust: zones.exhaust,
      supply: zones.supply,
      playing: zones.playing,
      powers: zones.powers,
      scry: zones.scry,
      attached: zones.attached,
      draw_blocked: zones.draw_blocked,
      retained: zones.retained,
      free_grants: zones.free_grants,
      cost_discounts:
        Map.new(zones.cost_discounts, fn {copy, amount} ->
          {copy, Spire.Quantity.mechanics(Spire.Quantity.literal(:energy, amount))}
        end),
      retain_grants: zones.retain_grants,
      known_top: zones.known_top,
      known_draw: zones.known_draw
    }
  end
end
