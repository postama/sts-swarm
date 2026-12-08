defmodule Spire.Target do
  @moduledoc "Typed actor references: concrete instance IDs or definition-relative bindings."
  @bindings [
    :self,
    :target,
    :chosen_enemy,
    :chosen_player,
    :all_players,
    :row_player,
    :source_player
  ]
  @events [:actor, :target]
  @type t ::
          String.t()
          | {:binding,
             :self
             | :target
             | :chosen_enemy
             | :chosen_player
             | :all_players
             | :row_player
             | :source_player}
          | {:event, :actor | :target}

  defguard is_target(value)
           when is_binary(value) or
                  value in [
                    {:binding, :self},
                    {:binding, :target},
                    {:binding, :chosen_enemy},
                    {:binding, :chosen_player},
                    {:binding, :all_players},
                    {:binding, :row_player},
                    {:binding, :source_player},
                    {:event, :actor},
                    {:event, :target}
                  ]

  def relative(name) when name in @bindings, do: {:binding, name}
  def event(name) when name in @events, do: {:event, name}
  def valid?(value) when is_target(value), do: true
  def valid?(_), do: false

  def bind(id, _bindings) when is_binary(id), do: id

  def bind({:event, name} = reference, bindings) when name in @events do
    key = if name == :actor, do: :event_actor, else: :event_target

    case Map.fetch(bindings, key) do
      :error -> reference
      {:ok, id} when is_binary(id) -> id
      _ -> raise ArgumentError, "the triggering event has no #{name} actor"
    end
  end

  def bind({:binding, name}, bindings) when name in @bindings do
    case Map.fetch!(bindings, name) do
      id when is_binary(id) ->
        id

      {:binding, same} = reference
      when same == name and name in [:chosen_enemy, :chosen_player] ->
        reference

      _ ->
        raise ArgumentError, "actor binding must resolve to an instance ID"
    end
  end

  def mechanics(id) when is_binary(id), do: id
  def mechanics({:binding, name}) when name in @bindings, do: %{binding: name}
  def mechanics({:event, name}) when name in @events, do: %{event_binding: name}
end
