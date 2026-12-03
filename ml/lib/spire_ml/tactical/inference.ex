defmodule SpireML.Tactical.Inference do
  @moduledoc "Batches leaf predictions across independent, seeded combat workers."
  use GenServer

  alias SpireML.Tactical.Model

  def with_guide({predict, parameters, schema}, 1, work) do
    work.(&Model.prediction(predict, parameters, schema, &1))
  end

  def with_guide(model, workers, work) do
    {:ok, server} = GenServer.start_link(__MODULE__, {model, workers})

    try do
      work.(fn frame -> GenServer.call(server, {:predict, frame}, :infinity) end)
    after
      GenServer.stop(server)
    end
  end

  @impl true
  def init({model, capacity}),
    do: {:ok, %{model: model, capacity: capacity, requests: [], timer: nil}}

  @impl true
  def handle_call({:predict, frame}, from, state) do
    state = %{state | requests: [{from, frame} | state.requests]}

    cond do
      length(state.requests) == state.capacity ->
        if state.timer, do: :erlang.cancel_timer(state.timer)
        {:noreply, predict(state)}

      state.timer == nil ->
        timer = :erlang.start_timer(1, self(), :flush)
        {:noreply, %{state | timer: timer}}

      true ->
        {:noreply, state}
    end
  end

  @impl true
  def handle_info({:timeout, timer, :flush}, %{timer: timer} = state),
    do: {:noreply, predict(state)}

  def handle_info({:timeout, _, :flush}, state), do: {:noreply, state}

  defp predict(state) do
    {clients, frames} = Enum.unzip(state.requests)
    {predict, parameters, schema} = state.model
    results = Model.predictions(predict, parameters, schema, frames, state.capacity)
    Enum.zip_with(clients, results, &GenServer.reply/2)
    %{state | requests: [], timer: nil}
  end
end
