defmodule Spire.Zones do
  @moduledoc "Ordered physical card-copy IDs. The last draw-pile item is the top, matching Python."
  defstruct draw: [],
            hand: [],
            discard: [],
            exhaust: [],
            playing: [],
            powers: [],
            draw_blocked: false

  @type t :: %__MODULE__{}

  def new(options \\ []) do
    zones = struct!(__MODULE__, options)
    validate!(zones)
  end

  def validate!(%__MODULE__{} = zones) do
    piles = [zones.draw, zones.hand, zones.discard, zones.exhaust, zones.playing, zones.powers]

    unless Enum.all?(piles, &is_list/1) and is_boolean(zones.draw_blocked) do
      raise ArgumentError, "invalid card zones"
    end

    ids = List.flatten(piles)

    unless Enum.all?(ids, &is_binary/1) and length(Enum.uniq(ids)) == length(ids) do
      raise ArgumentError, "card-copy IDs must be unique strings across all zones"
    end

    zones
  end

  def observe(%__MODULE__{} = zones) do
    %{
      draw_count: length(zones.draw),
      hand: zones.hand,
      discard: zones.discard,
      exhaust: zones.exhaust,
      playing: zones.playing,
      powers: zones.powers,
      draw_blocked: zones.draw_blocked
    }
  end
end
