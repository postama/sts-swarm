defmodule SpireSwarm.Transport do
  @moduledoc """
  Boundary between OTP control-plane processes and the host browser runtime.

  In the browser (Popcorn WASM), `SpireSwarm.Transport.Browser` delegates to
  `Popcorn.JS`. In native `mix test` runs, tests can inject a process-local or
  application-configured mock module implementing this behaviour.
  """

  @callback run_js(String.t(), map(), Popcorn.JS.run_opts()) ::
              {:ok, term()} | {:error, :timeout | {:js, term()}}
  @callback send_event(term()) :: :ok

  @spec impl() :: module()
  defp impl do
    Application.get_env(:spire_swarm, :transport, SpireSwarm.Transport.Browser)
  end

  @spec run_js(String.t(), map(), Popcorn.JS.run_opts()) ::
          {:ok, term()} | {:error, :timeout | {:js, term()}}
  def run_js(code, args \\ %{}, opts \\ []), do: impl().run_js(code, args, opts)

  @spec send_event(term()) :: :ok
  def send_event(payload), do: impl().send_event(payload)
end

defmodule SpireSwarm.Transport.Browser do
  @moduledoc false
  @behaviour SpireSwarm.Transport

  @impl true
  def run_js(code, args, opts), do: Popcorn.JS.run(code, args, opts)

  @impl true
  def send_event(payload), do: Popcorn.JS.send(payload)
end
