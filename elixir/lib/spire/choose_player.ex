defmodule Spire.ChoosePlayer do
  @moduledoc "A public living-player choice with a scoped recipient binding."
  alias Spire.{Program, State, Target}
  @enforce_keys [:owner, :body]
  defstruct [:owner, :body, auto_single: false]
  @type t :: %__MODULE__{}

  def new(owner, body, options \\ []) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid player choice owner")
    _ = Program.mechanics(body)
    auto_single = Keyword.get(options, :auto_single, false)

    unless Keyword.keys(options) -- [:auto_single] == [] and is_boolean(auto_single),
      do: raise(ArgumentError, "invalid player-choice resolution policy")

    %__MODULE__{owner: owner, body: body, auto_single: auto_single}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        Program.bind_targets(
          rule.body,
          Map.put(bindings, :chosen_player, Target.relative(:chosen_player))
        ),
        auto_single: rule.auto_single
      )

  def bind(rule, amount), do: %{rule | body: Program.bind(rule.body, amount)}
  def bind_context(rule, context), do: %{rule | body: Program.bind_context(rule.body, context)}

  def mechanics(rule),
    do: %{
      op: :choose_player,
      owner: Target.mechanics(rule.owner),
      body: Program.mechanics(rule.body),
      scope: :living_players,
      auto_single: rule.auto_single
    }

  def candidates(state, rule) do
    unless State.actor!(state, rule.owner).role == :player,
      do: raise(ArgumentError, "player choice owner must be a player")

    for({id, actor} <- state.actors, actor.role == :player and actor.hp > 0, do: id)
    |> Enum.sort()
  end
end
