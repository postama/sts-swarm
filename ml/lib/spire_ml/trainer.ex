defmodule SpireML.Trainer do
  @moduledoc false
  import Bitwise

  @mask64 0xFFFFFFFFFFFFFFFF

  def initialize(model, network, batch, config, compiler) do
    {init, _update} = train_step(model, network, config)
    initialize_state(init, batch, compiler)
  end

  def fit(model, network, examples, schema, config, compiler, start, round) do
    {init, update} = train_step(model, network, config)
    update = Nx.Defn.jit(update, compiler)
    shuffled = shuffle(examples, config["seed"] + round)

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
    Axon.Loop.train_step(network, &model.loss/2, adam(config["learning_rate"]),
      seed: config["seed"]
    )
  end

  def adam(learning_rate, opts \\ []) do
    {init, update} = Polaris.Optimizers.adam(Keyword.put(opts, :learning_rate, learning_rate))
    {_, clip} = Polaris.Updates.clip_by_global_norm(max_norm: 5.0)

    {init,
     fn gradients, state, params ->
       {gradients, _} = clip.(gradients, {}, params)
       update.(gradients, state, params)
     end}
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

  defp shuffle(items, seed) do
    {keyed, _} =
      Enum.map_reduce(items, seed &&& @mask64, fn item, state ->
        {key, next} = splitmix64(state)
        {{key, item}, next}
      end)

    keyed |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1))
  end

  defp splitmix64(state) do
    next = state + 0x9E3779B97F4A7C15 &&& @mask64
    z = bxor(next, next >>> 30) * 0xBF58476D1CE4E5B9 &&& @mask64
    z = bxor(z, z >>> 27) * 0x94D049BB133111EB &&& @mask64
    {bxor(z, z >>> 31) &&& @mask64, next}
  end
end
