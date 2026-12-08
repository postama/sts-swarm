defmodule Spire.Shuffle do
  @moduledoc "Explicit draw-pile shuffle, preserving known contents while hiding the new order."
  alias Spire.{Event, Quantity, Reactions, RNG, State, Target}
  @enforce_keys [:owner]
  defstruct [:owner]
  @type t :: %__MODULE__{}
  def new(owner) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid shuffle owner")
    %__MODULE__{owner: owner}
  end

  def bind_targets(rule, bindings), do: new(Target.bind(rule.owner, bindings))

  def mechanics(rule),
    do: %{
      op: :shuffle_draw_pile,
      owner: Target.mechanics(rule.owner),
      preserve_known_contents: true,
      reveal_order: false
    }

  def uncertain?(state, rule), do: length(State.zones!(state, rule.owner).draw) > 1

  def resolve(state, rule) do
    unless State.actor!(state, rule.owner).role == :player,
      do: raise(ArgumentError, "shuffle requires a player's draw pile")

    zones = State.zones!(state, rule.owner)
    {draw, rng} = RNG.shuffle(state.rng, zones.draw)
    contents = Enum.sort(Enum.uniq(zones.known_draw ++ zones.known_top))
    known_top = if length(draw) == 1 and hd(draw) in contents, do: draw, else: []
    zones = %{zones | draw: draw, known_top: known_top, known_draw: contents}
    state = State.put_zones(%{state | rng: rng}, rule.owner, zones)

    state =
      Reactions.record(
        state,
        Event.new(:draw_pile_shuffled, rule.owner, Quantity.literal(:count, 1))
      )

    {state, Map.put(mechanics(rule), :draw_count, length(draw))}
  end
end
