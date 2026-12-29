defmodule SpireSwarm.EngineUpdate do
  @moduledoc "OTP owner of the deployed engine update and reload state machine."
  use GenServer
  alias SpireSwarm.{Session, Transport}
  @default_name :spire_swarm_engine_update

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)

    if name,
      do: GenServer.start_link(__MODULE__, init_opts, name: name),
      else: GenServer.start_link(__MODULE__, init_opts)
  end

  def initialize(server \\ @default_name, version, auto_reload),
    do: GenServer.cast(server, {:initialize, version, auto_reload})

  def notice(server \\ @default_name, version), do: GenServer.cast(server, {:notice, version})
  def reconnect(server \\ @default_name), do: GenServer.cast(server, :reconnect)
  def mismatch(server \\ @default_name), do: GenServer.cast(server, :mismatch)

  def fetch_result(server \\ @default_name, token, version),
    do: GenServer.cast(server, {:fetch_result, token, version})

  def drain_ready(server \\ @default_name), do: GenServer.cast(server, :drain_ready)

  def idle(server \\ @default_name, idle?, closed?),
    do: GenServer.cast(server, {:idle, idle?, closed?})

  def flush_result(server \\ @default_name, idle?, closed?, attempt \\ nil),
    do: GenServer.cast(server, {:flush_result, idle?, closed?, attempt})

  def flush_failed(server \\ @default_name, idle?, closed?),
    do: GenServer.cast(server, {:flush_failed, idle?, closed?})

  def storage_result(server \\ @default_name, ok?),
    do: GenServer.cast(server, {:storage_result, ok?})

  def target_version(server \\ @default_name), do: GenServer.call(server, :target_version)

  @impl true
  def init(opts),
    do:
      {:ok,
       %{
         phase: :idle,
         target: nil,
         current: nil,
         auto_reload: true,
         checking: nil,
         checking_notices: MapSet.new(),
         queued: false,
         notices: MapSet.new(),
         unchanged: MapSet.new(),
         drain_started: false,
         finalizing: false,
         idle: false,
         closed: false,
         flush_retry_ms: Keyword.get(opts, :flush_retry_ms, 1_000),
         max_flush_retries: Keyword.get(opts, :max_flush_retries, 2),
         flush_retries: 0,
         flush_timer: nil,
         emit: Keyword.get(opts, :emit_fun, &Transport.send_event/1),
         session: Keyword.get(opts, :session, :spire_swarm_session),
         control: Keyword.get(opts, :control, :spire_swarm_control)
       }}

  @impl true
  def handle_call(:target_version, _from, s), do: {:reply, s.target, s}

  @impl true
  def handle_cast({:initialize, version, auto}, s) when is_binary(version) do
    cancel_timer(s.flush_timer)
    Session.set_flags(s.session, %{updating: false})

    {:noreply,
     %{
       s
       | phase: :idle,
         target: nil,
         current: version,
         auto_reload: auto,
         checking: nil,
         checking_notices: MapSet.new(),
         queued: false,
         notices: MapSet.new(),
         unchanged: MapSet.new(),
         drain_started: false,
         finalizing: false,
         idle: false,
         closed: false,
         flush_retries: 0,
         flush_timer: nil
     }}
  end

  def handle_cast({:notice, version}, s), do: {:noreply, trigger(s, {:notice, version})}
  def handle_cast(:reconnect, s), do: {:noreply, trigger(s, :force)}
  def handle_cast(:mismatch, s), do: {:noreply, trigger(s, :force)}

  def handle_cast({:fetch_result, token, version}, %{checking: token} = s) do
    batch = s.checking_notices
    s = %{s | checking: nil, checking_notices: MapSet.new()}

    s =
      cond do
        valid?(version) and s.phase == :idle and version != s.current ->
          begin_update(s, version)

        valid?(version) and version == s.current ->
          %{s | unchanged: MapSet.union(s.unchanged, batch)}

        true ->
          s
      end

    if s.queued and s.phase == :idle,
      do: {:noreply, request_check(%{s | queued: false})},
      else: {:noreply, s}
  end

  def handle_cast({:fetch_result, _token, _version}, s), do: {:noreply, s}

  def handle_cast(:drain_ready, %{phase: :draining} = s) do
    s = %{s | drain_started: true}
    {:noreply, maybe_flush(s)}
  end

  def handle_cast(:drain_ready, s), do: {:noreply, s}

  def handle_cast({:idle, idle?, closed?}, s) do
    s = %{s | idle: idle?, closed: closed?}
    {:noreply, if(idle? and not closed?, do: maybe_flush(s), else: s)}
  end

  def handle_cast(
        {:flush_result, idle?, closed?, attempt},
        %{phase: :draining, finalizing: :flush} = s
      ) do
    s = %{s | idle: idle?, closed: closed?, flush_retries: 0}

    cond do
      not idle? or closed? ->
        cancel_timer(s.flush_timer)
        {:noreply, %{s | finalizing: false, flush_timer: nil}}

      not s.auto_reload ->
        cancel_timer(s.flush_timer)
        s = %{s | phase: :update_available, finalizing: false, flush_timer: nil, flush_retries: 0}
        emit_state(s)
        {:noreply, s}

      repeated_attempt?(attempt, s.current, s.target) ->
        cancel_timer(s.flush_timer)
        s = %{s | phase: :reload_blocked, finalizing: false, flush_timer: nil, flush_retries: 0}
        emit_state(s)
        {:noreply, s}

      true ->
        cancel_timer(s.flush_timer)
        emit(s, %{"event" => "engine_update_persist", "target_version" => s.target})
        {:noreply, %{s | finalizing: :persist, flush_timer: nil, flush_retries: 0}}
    end
  end

  def handle_cast({:flush_failed, idle?, closed?}, %{phase: :draining, finalizing: :flush} = s) do
    s = %{s | idle: idle?, closed: closed?, finalizing: false}

    cond do
      closed? ->
        {:noreply, s}

      s.flush_retries < s.max_flush_retries ->
        timer = Process.send_after(self(), :retry_flush, s.flush_retry_ms)
        {:noreply, %{s | flush_retries: s.flush_retries + 1, flush_timer: timer}}

      true ->
        phase = if s.auto_reload, do: :reload_blocked, else: :update_available
        s = %{s | phase: phase, flush_timer: nil}
        emit_state(s)
        {:noreply, s}
    end
  end

  def handle_cast({:flush_failed, _idle?, _closed?}, s), do: {:noreply, s}

  def handle_cast({:flush_result, _idle?, _closed?, _attempt}, s), do: {:noreply, s}

  def handle_cast({:storage_result, ok?}, %{phase: :draining, finalizing: :persist} = s)
      when is_boolean(ok?) do
    phase = if ok?, do: :reloading, else: :reload_blocked
    s = %{s | phase: phase, finalizing: false}
    emit_state(s)
    if ok?, do: emit(s, %{"event" => "engine_update_reload"})
    {:noreply, s}
  end

  def handle_cast({:storage_result, _ok?}, s), do: {:noreply, s}

  def handle_cast(_, s), do: {:noreply, s}

  @impl true
  def handle_info(:retry_flush, s) do
    {:noreply, maybe_flush(%{s | flush_timer: nil})}
  end

  defp trigger(%{current: nil} = s, _), do: s
  defp trigger(%{phase: phase} = s, _) when phase != :idle, do: s

  defp trigger(s, {:notice, v}) when is_binary(v) do
    cond do
      v == s.current or MapSet.member?(s.unchanged, v) -> s
      s.checking -> %{s | notices: MapSet.put(s.notices, v), queued: true}
      true -> request_check(%{s | notices: MapSet.put(s.notices, v)})
    end
  end

  defp trigger(s, :force), do: if(s.checking, do: %{s | queued: true}, else: request_check(s))
  defp trigger(s, _), do: s

  defp request_check(s) do
    token = System.unique_integer([:positive])
    emit(s, %{"event" => "engine_update_fetch", "token" => token})
    %{s | checking: token, checking_notices: s.notices, notices: MapSet.new()}
  end

  defp begin_update(s, version) do
    s = %{s | phase: :draining, target: version, drain_started: false}
    Session.set_flags(s.session, %{updating: true})
    _ = Session.set_auto_tick(s.session, false)
    GenServer.cast(s.control, {:engine_update_target, version})
    emit(s, %{"event" => "engine_update_drain"})
    emit_state(s)
    s
  end

  defp maybe_flush(
         %{phase: :draining, drain_started: true, finalizing: false, idle: true, closed: false} =
           s
       ) do
    cancel_timer(s.flush_timer)
    emit(s, %{"event" => "engine_update_flush"})
    %{s | finalizing: :flush, flush_timer: nil}
  end

  defp maybe_flush(s), do: s

  defp emit_state(s),
    do:
      emit(s, %{
        "event" => "engine_update_state",
        "status" => Atom.to_string(s.phase),
        "target_version" => s.target
      })

  defp repeated_attempt?(attempt, current, target) when is_map(attempt),
    do: Map.get(attempt, "from") == current and Map.get(attempt, "to") == target

  defp repeated_attempt?(_, _, _), do: false
  defp emit(s, event), do: s.emit.(event)
  defp valid?(v), do: is_binary(v) and Regex.match?(~r/\A[a-f0-9]{64}\z/, v)

  defp cancel_timer(nil), do: :ok
  defp cancel_timer(timer), do: Process.cancel_timer(timer)

  @impl true
  def terminate(_reason, s) do
    cancel_timer(s.flush_timer)
    :ok
  end
end
