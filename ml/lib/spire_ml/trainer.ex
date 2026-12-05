defmodule SpireML.Trainer do
  @moduledoc false
  alias Spire.RNG

  def initialize(model, network, batch, config, compiler) do
    {init, _update} = train_step(model, network, config)
    initialize_state(init, batch, compiler)
  end

  def fit(model, network, examples, schema, config, compiler, start, round) do
    {init, update} = train_step(model, network, config)
    update = Nx.Defn.jit(update, compiler)
    {shuffled, _} = RNG.shuffle(RNG.new(config["seed"] + round), examples)

    batches =
      shuffled
      |> Enum.chunk_every(config["batch_size"])
      |> Enum.map(&model.batch(&1, schema))

    initial = start || initialize_state(init, hd(batches), compiler)

    {losses, state} =
      Enum.map_reduce(1..config["epochs"], initial, fn epoch, state ->
        state = %{state | i: Nx.tensor(0), loss: Nx.tensor(0.0)}

        state =
          Enum.reduce(batches, state, fn batch, state ->
            # Axon overwrites these fields. Fixed input shapes avoid extra EXLA compilations.
            state = %{state | y_true: Nx.tensor(0.0), y_pred: Nx.tensor(0.0)}
            update.(batch, state)
          end)

        loss = Nx.to_number(state.loss)
        IO.puts("  Epoch #{epoch} loss #{Float.round(loss, 5)}")
        {loss, state}
      end)

    {initial, state, losses}
  end

  defp train_step(model, network, config) do
    optimizer = Polaris.Optimizers.adam(learning_rate: config["learning_rate"])
    Axon.Loop.train_step(network, &model.loss/2, optimizer, seed: config["seed"])
  end

  defp initialize_state(init, batch, compiler) do
    Nx.Defn.jit(init, compiler).(batch, Axon.ModelState.empty())
  end

  def resume(checkpoint) do
    %{
      model_state: Nx.deserialize(checkpoint.parameters),
      optimizer_state: Nx.deserialize(checkpoint.optimizer),
      loss_scale_state: %{},
      i: Nx.tensor(0),
      loss: Nx.tensor(0.0),
      y_true: Nx.tensor(0.0),
      y_pred: Nx.tensor(0.0)
    }
  end

  def compiler_options("evaluator"), do: [compiler: Nx.Defn.Evaluator]

  def compiler_options("exla") do
    unless Code.ensure_loaded?(EXLA),
      do: raise(ArgumentError, "set MIX_ENV=accelerated to use the EXLA CPU compiler")

    [compiler: EXLA, client: :host]
  end
end
