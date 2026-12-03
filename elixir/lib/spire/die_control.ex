defmodule Spire.DieControl do
  @moduledoc "Reusable pre-lock die control; tentative choices are charged only on commitment."
  alias Spire.{Condition, Die, Effect, Resolver, State}
  @enforce_keys [:mode]
  defstruct [:mode, delta: 0, max_uses: 1, condition: %Condition{op: :all, arguments: []}]
  @type t :: %__MODULE__{}

  def new(mode, options \\ []) do
    control = struct!(__MODULE__, Keyword.put(options, :mode, mode))

    unless mode in [:adjust, :reroll, :select] and is_integer(control.max_uses) and
             control.max_uses > 0 and
             is_struct(control.condition, Condition) and
             ((mode == :adjust and control.delta in [-1, 1]) or
                (mode != :adjust and control.delta == 0)) do
      raise ArgumentError, "invalid die control"
    end

    control
  end

  def bind_targets(%__MODULE__{} = control, bindings),
    do: %{control | condition: Condition.bind_targets(control.condition, bindings)}

  def register(%State{} = state, id, %__MODULE__{} = control) when is_binary(id) do
    if Map.has_key?(state.die_controls, id),
      do: raise(ArgumentError, "duplicate die-control instance")

    %{state | die_controls: Map.put(state.die_controls, id, control)}
  end

  def available(%State{} = state) do
    if state.die.locked or is_nil(state.die.face) do
      []
    else
      state.die_controls
      |> Enum.filter(fn {id, control} ->
        Map.get(state.die_control_uses, id, 0) < control.max_uses and
          Condition.evaluate(control.condition, state)
      end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()
    end
  end

  def choices(state) do
    for id <- available(state),
        choice <- if(state.die_controls[id].mode == :select, do: Enum.to_list(1..6), else: [nil]),
        choice != state.die.face,
        do: {:die_control, id, choice}
  end

  def use(state, owner, id, choice \\ nil, mode \\ :execute) do
    unless {:die_control, id, choice} in choices(state),
      do: raise(ArgumentError, "die control is not available")

    control = state.die_controls[id]

    case control.mode do
      :reroll ->
        state = charge(state, id)
        marker = %{op: :die_control_used, control: id, mode: :reroll}

        if mode == :preview do
          die = %{state.die | pending: nil, face: state.die.initial}
          {:chance, %{state | die: die}, [marker], Resolver.chance(Effect.roll_die(owner))}
        else
          {state, roll} = Resolver.resolve(state, Effect.roll_die(owner))
          {state, [marker, roll]}
        end

      :adjust ->
        face = Integer.mod(state.die.initial - 1 + control.delta, 6) + 1

        face =
          if state.die.pending == id and state.die.face == face, do: state.die.initial, else: face

        tentative(state, id, face)

      :select ->
        tentative(state, id, choice)
    end
  end

  def commit(%State{die: %{pending: nil}} = state), do: {state, []}

  def commit(%State{} = state) do
    id = state.die.pending

    if state.die.face == state.die.initial,
      do: raise(ArgumentError, "unchanged die cannot have a pending control")

    state = charge(state, id)
    {%{state | die: %{state.die | pending: nil}}, [%{op: :die_control_committed, control: id}]}
  end

  def validate_state!(%State{} = state) do
    Enum.each(state.die_controls, fn {id, control} ->
      unless is_binary(id) and is_struct(control, __MODULE__),
        do: raise(ArgumentError, "invalid die-control definition")

      _ = new(control.mode, Map.to_list(Map.from_struct(control)) |> Keyword.delete(:mode))
    end)

    unless Enum.all?(state.die_control_uses, fn {id, uses} ->
             is_binary(id) and is_integer(uses) and uses >= 0 and
               Map.has_key?(state.die_controls, id) and
               uses <= state.die_controls[id].max_uses
           end),
           do: raise(ArgumentError, "invalid die-control usage")

    if not is_nil(state.die.pending) do
      control = Map.fetch!(state.die_controls, state.die.pending)

      unless control.mode in [:adjust, :select] and
               Map.get(state.die_control_uses, state.die.pending, 0) < control.max_uses,
             do: raise(ArgumentError, "invalid pending die-control commitment")

      if control.mode == :adjust and
           state.die.face != Integer.mod(state.die.initial - 1 + control.delta, 6) + 1,
         do: raise(ArgumentError, "pending adjustment does not match the die")
    end

    state
  end

  def mechanics(%__MODULE__{} = control),
    do: %{
      mode: control.mode,
      delta: control.delta,
      max_uses: control.max_uses,
      condition: Condition.mechanics(control.condition)
    }

  defp tentative(state, id, face) do
    pending = if face == state.die.initial, do: nil, else: id
    die = Die.validate!(%{state.die | face: face, pending: pending})
    {%{state | die: die}, [%{op: :die_tentative, control: id, face: face}]}
  end

  defp charge(state, id) do
    control = Map.fetch!(state.die_controls, id)
    uses = Map.get(state.die_control_uses, id, 0)
    if uses >= control.max_uses, do: raise(ArgumentError, "die-control uses exhausted")
    %{state | die_control_uses: Map.put(state.die_control_uses, id, uses + 1)}
  end
end
