defmodule Spire.CardAbilities do
  @moduledoc "Installs copy-bound intrinsic abilities using the shared reaction interpreter."
  alias Spire.{CardMove, Catalog, State, Trigger}

  @doc "Refresh after acquisition, removal or upgrade. Pending snapshots keep their original body."
  def sync(%State{} = state, %Catalog{} = catalog, owner) do
    zones = State.zones!(state, owner)

    expected =
      CardMove.zones()
      |> Enum.flat_map(&Map.fetch!(zones, &1))
      |> Enum.flat_map(fn copy ->
        card = Catalog.card!(catalog, copy)

        card.intrinsic
        |> Enum.with_index()
        |> Enum.map(fn {trigger, index} ->
          {id(owner, copy, index),
           Trigger.bind_targets(trigger, %{self: owner, source_card: copy})}
        end)
      end)
      |> Map.new()

    triggers =
      state.reactions.triggers
      |> Enum.reject(fn {id, _trigger} -> String.starts_with?(id, prefix(owner)) end)
      |> Map.new()
      |> Map.merge(expected)

    %{state | reactions: %{state.reactions | triggers: triggers}}
  end

  defp prefix(owner), do: "@intrinsic/" <> Base.url_encode64(owner, padding: false) <> "/"

  defp id(owner, copy, index),
    do:
      prefix(owner) <> Base.url_encode64(copy, padding: false) <> "/" <> Integer.to_string(index)
end
