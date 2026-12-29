defmodule SpireSwarm.Mesh.SignalingDriver do
  @moduledoc """
  Behaviour abstracting the signaling WebSocket so `SpireSwarm.Mesh` runs
  identically in Popcorn (browser) and in native `mix test`.
  """

  @callback connect(mesh_pid :: pid(), url :: String.t()) ::
              {:ok, handle :: term()} | {:error, term()}
  @callback send_text(handle :: term(), text :: String.t()) :: :ok | {:error, term()}
  @callback close(handle :: term()) :: :ok
end

defmodule SpireSwarm.Mesh.BrowserSignalingDriver do
  @moduledoc false
  @behaviour SpireSwarm.Mesh.SignalingDriver

  alias SpireSwarm.Transport

  @connect_js """
  ({ target, url }, { send }) => {
    let upgraded = false;
    const socket = new WebSocket(url);
    socket.onopen = () => {
      upgraded = true;
      send(target, ["ws_open"]);
    };
    socket.onmessage = ({ data }) => send(target, ["ws_message", data]);
    socket.onclose = async () => {
      if (!upgraded) {
        try {
          const httpUrl = new URL(url);
          httpUrl.protocol = httpUrl.protocol === "wss:" ? "https:" : "http:";
          const res = await fetch(httpUrl, { cache: "no-store", signal: AbortSignal.timeout(5000) });
          if (res.status === 403) {
            send(target, ["ws_forbidden"]);
            return;
          }
        } catch {}
      }
      send(target, ["ws_close"]);
    };
    socket.onerror = () => {};
    return new TrackedValue(socket, () => {
      try { socket.close(); } catch {}
    });
  }
  """

  @send_js """
  ({ handle, text }) => {
    if (handle.readyState === WebSocket.OPEN) {
      handle.send(text);
      return true;
    }
    return false;
  }
  """

  @close_js """
  ({ handle }) => {
    try { handle.close(); } catch {}
    return true;
  }
  """

  @impl true
  def connect(mesh_pid, url) do
    Transport.run_js(@connect_js, %{target: mesh_pid, url: url})
  end

  @impl true
  def send_text(handle, text) do
    case Transport.run_js(@send_js, %{handle: handle, text: text}) do
      {:ok, true} -> :ok
      {:ok, false} -> {:error, :socket_not_open}
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  def close(handle) do
    _ = Transport.run_js(@close_js, %{handle: handle})
    :ok
  end
end

defmodule SpireSwarm.Mesh do
  @moduledoc """
  OTP coordinator for the leaderless WebRTC mesh.

  Manages the signaling WebSocket lifecycle (20 s ping/pong heartbeat, reconnect
  with stable `reconnect_token`, 5 s reconcile loop), supervises remote peers
  via `SpireSwarm.PeerSupervisor`, routes anti-entropy sync batches and live
  messages into `SpireSwarm.Replica`, and broadcasts presence + gossip.
  """

  use GenServer

  alias SpireSwarm.Peer
  alias SpireSwarm.PeerSupervisor
  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica

  @heartbeat_interval_ms 20_000
  @reconcile_interval_ms 5_000
  @reconnect_delay_ms 1_000
  @presence_interval_ms 2_000
  @presence_timeout_ms 7_000

  def start_link(opts) do
    {name, init_opts} = Keyword.pop(opts, :name)

    if name do
      GenServer.start_link(__MODULE__, init_opts, name: name)
    else
      GenServer.start_link(__MODULE__, init_opts)
    end
  end

  def broadcast(mesh, message, source_remote_id \\ nil) do
    GenServer.cast(mesh, {:broadcast, message, source_remote_id})
  end

  def record_completion(mesh, slot, count) do
    GenServer.cast(mesh, {:record_completion, slot, count})
  end

  def publish_presence(mesh) do
    GenServer.cast(mesh, :publish_presence)
  end

  def snapshot(mesh) do
    GenServer.call(mesh, :snapshot)
  end

  def announce_engine_update(mesh, engine_version, updating? \\ true) do
    GenServer.cast(mesh, {:announce_engine_update, engine_version, updating?})
  end

  def flush(mesh), do: GenServer.call(mesh, :flush)

  def close(mesh) do
    GenServer.stop(mesh, :normal)
  end

  @impl true
  def init(opts) do
    Process.flag(:fullsweep_after, 20)
    peer_id = Keyword.fetch!(opts, :peer_id)
    url = Keyword.fetch!(opts, :url)
    hello = Keyword.fetch!(opts, :hello)
    replica = Keyword.fetch!(opts, :replica)
    peer_supervisor = Keyword.get(opts, :peer_supervisor, :spire_swarm_peer_supervisor)

    signaling_driver =
      Keyword.get(opts, :signaling_driver, SpireSwarm.Mesh.BrowserSignalingDriver)

    peer_driver = Keyword.get(opts, :peer_driver, SpireSwarm.Peer.BrowserDriver)
    ice_servers = Keyword.get(opts, :ice_servers, [])
    now_fun = Keyword.get(opts, :clock_fun, fn -> System.monotonic_time(:millisecond) end)
    notify_pid = Keyword.get(opts, :notify_pid)

    reconnect_token =
      Keyword.get_lazy(opts, :reconnect_token, fn ->
        :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
      end)

    state = %{
      peer_id: peer_id,
      reconnect_token: reconnect_token,
      url: url,
      hello: hello,
      replica: replica,
      peer_supervisor: peer_supervisor,
      signaling_driver: signaling_driver,
      peer_driver: peer_driver,
      ice_servers: ice_servers,
      now_fun: now_fun,
      completions: %{},
      notify_pid: notify_pid,
      on_event: Keyword.get(opts, :on_event),
      socket: nil,
      joined: false,
      ever_joined: false,
      updating_target: nil,
      updating_peers: %{},
      awaiting_pong: false,
      present: MapSet.new(),
      peers: %{},
      rejected: 0,
      engine_mismatch: false,
      sync: %{requests: 0, sent_manifests: 0, sent_results: 0},
      heartbeat_interval_ms: Keyword.get(opts, :heartbeat_interval_ms, @heartbeat_interval_ms),
      reconcile_interval_ms: Keyword.get(opts, :reconcile_interval_ms, @reconcile_interval_ms),
      reconnect_delay_ms: Keyword.get(opts, :reconnect_delay_ms, @reconnect_delay_ms),
      presence_interval_ms: Keyword.get(opts, :presence_interval_ms, @presence_interval_ms),
      presence_timeout_ms: Keyword.get(opts, :presence_timeout_ms, @presence_timeout_ms),
      presence_checked_at_ms: System.monotonic_time(:millisecond),
      heartbeat_timer: nil,
      reconcile_timer: nil,
      reconnect_timer: nil,
      presence_timer: nil
    }

    presence_timer = Process.send_after(self(), :presence_tick, state.presence_interval_ms)
    send(self(), :connect_signaling)
    {:ok, %{state | presence_timer: presence_timer}}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    ready_ids =
      for {id, %{phase: :ready}} <- state.peers, do: id

    snap = %{
      peer_id: state.peer_id,
      joined: state.joined,
      present: MapSet.to_list(state.present) |> Enum.sort(),
      connected: length(ready_ids),
      ready_peers: Enum.sort(ready_ids),
      rejected: state.rejected,
      engine_mismatch: state.engine_mismatch,
      updating_peers: state.updating_peers,
      sync: state.sync
    }

    {:reply, snap, state}
  end

  def handle_call(:flush, _from, state) do
    for {_id, %{pid: pid, phase: :ready}} <- state.peers do
      try do
        Peer.status(pid)
      catch
        :exit, _ -> :ok
      end
    end

    {:reply, :ok, state}
  end

  @impl true
  def handle_cast({:announce_engine_update, version, updating?}, state) do
    if state.joined and state.socket, do: send_engine_update(state, version, updating?)
    {:noreply, %{state | updating_target: if(updating?, do: version)}}
  end

  def handle_cast({:broadcast, message, source_remote_id}, state) do
    do_broadcast(state, message, source_remote_id)
    {:noreply, state}
  end

  def handle_cast(:publish_presence, state) do
    {presence, state} = presence_message(state)

    do_broadcast(state, presence, nil)
    {:noreply, state}
  end

  def handle_cast({:record_completion, slot, count}, state)
      when is_integer(slot) and is_integer(count) and count > 0 do
    workers = Map.get(state.hello, "workers", 0)

    if slot >= 0 and slot < workers do
      at = state.now_fun.()
      entries = Map.get(state.completions, slot, [])
      {:noreply, put_in(state.completions[slot], [{at, count} | entries])}
    else
      {:noreply, state}
    end
  end

  def handle_cast({:record_completion, _slot, _count}, state), do: {:noreply, state}

  # Browser signaling events via Popcorn.JS `{:wasm, ...}`
  @impl true
  def handle_info({:wasm, ["ws_open"]}, state), do: handle_info(:ws_open, state)

  def handle_info({:wasm, ["ws_message", data]}, state),
    do: handle_info({:ws_message, data}, state)

  def handle_info({:wasm, ["ws_close"]}, state), do: handle_info(:ws_close, state)
  def handle_info({:wasm, ["ws_forbidden"]}, state), do: handle_info(:ws_forbidden, state)

  def handle_info(:connect_signaling, state) do
    state = %{state | reconnect_timer: nil}

    case state.signaling_driver.connect(self(), state.url) do
      {:ok, socket} ->
        {:noreply, %{state | socket: socket}}

      {:error, _reason} ->
        timer = Process.send_after(self(), :connect_signaling, state.reconnect_delay_ms)
        {:noreply, %{state | reconnect_timer: timer}}
    end
  end

  def handle_info(:ws_open, state) do
    join =
      JSON.encode!(%{
        "type" => "join",
        "peer_id" => state.peer_id,
        "reconnect_token" => state.reconnect_token,
        "engine_version" => state.hello["engine_version"]
      })

    _ = state.signaling_driver.send_text(state.socket, join)
    cancel_timer(state.heartbeat_timer)
    hb = Process.send_after(self(), :heartbeat_tick, state.heartbeat_interval_ms)
    {:noreply, %{state | awaiting_pong: false, heartbeat_timer: hb}}
  end

  def handle_info(:heartbeat_tick, %{socket: nil} = state), do: {:noreply, state}

  def handle_info(:heartbeat_tick, %{awaiting_pong: true} = state) do
    state.signaling_driver.close(state.socket)
    handle_info(:ws_close, state)
  end

  def handle_info(:heartbeat_tick, state) do
    _ = state.signaling_driver.send_text(state.socket, "ping")
    hb = Process.send_after(self(), :heartbeat_tick, state.heartbeat_interval_ms)
    {:noreply, %{state | awaiting_pong: true, heartbeat_timer: hb}}
  end

  def handle_info({:ws_message, "pong"}, state) do
    {:noreply, %{state | awaiting_pong: false}}
  end

  def handle_info({:ws_message, raw_json}, state) do
    case JSON.decode(raw_json) do
      {:ok, %{"type" => "peers", "peers" => peer_ids}} when is_list(peer_ids) ->
        present = MapSet.new(peer_ids) |> MapSet.delete(state.peer_id)
        reconnected? = state.ever_joined

        state = %{
          state
          | joined: true,
            ever_joined: true,
            present: present,
            updating_peers: Map.take(state.updating_peers, peer_ids)
        }

        if state.updating_target && state.socket do
          send_engine_update(state, state.updating_target, true)
        end

        state = reconcile(state)
        cancel_timer(state.reconcile_timer)
        rec = Process.send_after(self(), :reconcile_tick, state.reconcile_interval_ms)
        notify(state, {:mesh_joined, state.peer_id})
        if reconnected?, do: notify(state, {:mesh_reconnected, state.peer_id})
        emit_state(state)
        {:noreply, %{state | reconcile_timer: rec}}

      {:ok, %{"type" => "peer_joined", "peer_id" => remote_id}}
      when is_binary(remote_id) and remote_id != state.peer_id ->
        state = %{state | present: MapSet.put(state.present, remote_id)}
        {:noreply, reconcile(state)}

      {:ok, %{"type" => "peer_left", "peer_id" => remote_id}} when is_binary(remote_id) ->
        state = %{state | present: MapSet.delete(state.present, remote_id)}

        state =
          case Map.get(state.peers, remote_id) do
            %{pid: pid, phase: :negotiating} ->
              _ = PeerSupervisor.stop_peer(state.peer_supervisor, pid)
              %{state | peers: Map.delete(state.peers, remote_id)}

            _ ->
              state
          end

        {removed, updating_peers} = Map.pop(state.updating_peers, remote_id)
        state = %{state | updating_peers: updating_peers}
        if removed, do: emit_state(state)
        {:noreply, state}

      {:ok, %{"type" => "engine_update", "engine_version" => version} = message}
      when is_binary(version) ->
        from = message["from"]
        updating? = message["updating"] == true

        state =
          if is_binary(from) and from != state.peer_id do
            if updating? do
              put_in(state.updating_peers[from], version)
            else
              %{state | updating_peers: Map.delete(state.updating_peers, from)}
            end
          else
            state
          end

        notify(state, {:mesh_engine_update, version, from, updating?})
        emit_state(state)
        {:noreply, state}

      {:ok, %{"type" => "signal", "from" => remote_id, "signal" => signal}}
      when is_binary(remote_id) and is_map(signal) ->
        {pid, state} = ensure_peer(state, remote_id, false)
        if pid, do: Peer.signal(pid, signal)
        {:noreply, state}

      _ ->
        {:noreply, state}
    end
  end

  def handle_info(:ws_forbidden, state) do
    notify(state, {:mesh_locked})
    {:stop, :normal, state}
  end

  def handle_info(:ws_close, state) do
    cancel_timer(state.heartbeat_timer)
    cancel_timer(state.reconcile_timer)

    # Drop only peers still negotiating; open direct channels survive signaling reconnects
    peers =
      Enum.reduce(state.peers, %{}, fn
        {_remote_id, %{pid: pid, phase: :negotiating}}, acc ->
          _ = PeerSupervisor.stop_peer(state.peer_supervisor, pid)
          acc

        {remote_id, info}, acc ->
          Map.put(acc, remote_id, info)
      end)

    cancel_timer(state.reconnect_timer)
    reconnect = Process.send_after(self(), :connect_signaling, state.reconnect_delay_ms)

    state = %{
      state
      | socket: nil,
        joined: false,
        awaiting_pong: false,
        peers: peers,
        heartbeat_timer: nil,
        reconcile_timer: nil,
        reconnect_timer: reconnect
    }

    emit_state(state)
    {:noreply, state}
  end

  def handle_info(:reconcile_tick, state) do
    state = reconcile(state)

    rec =
      if state.joined,
        do: Process.send_after(self(), :reconcile_tick, state.reconcile_interval_ms),
        else: nil

    {:noreply, %{state | reconcile_timer: rec}}
  end

  def handle_info(:presence_tick, state) do
    now = System.monotonic_time(:millisecond)

    expired? =
      compute_peer_ids(state, state.presence_checked_at_ms) != compute_peer_ids(state, now)

    {presence, state} = presence_message(state)

    do_broadcast(state, presence, nil)
    timer = Process.send_after(self(), :presence_tick, state.presence_interval_ms)
    state = %{state | presence_timer: timer, presence_checked_at_ms: now}
    if expired?, do: emit_state(state)
    {:noreply, state}
  end

  # --- Peer notifications ---

  def handle_info({:peer_signal, remote_id, signal}, state) do
    if state.socket do
      payload = JSON.encode!(%{"type" => "signal", "to" => remote_id, "signal" => signal})
      _ = state.signaling_driver.send_text(state.socket, payload)
    end

    {:noreply, state}
  end

  def handle_info({:peer_glare_drop, remote_id, offer_signal}, state) do
    state = %{state | peers: Map.delete(state.peers, remote_id)}
    {pid, state} = ensure_peer(state, remote_id, false)
    if pid, do: Peer.signal(pid, offer_signal)
    {:noreply, state}
  end

  def handle_info({:peer_open, remote_id}, state) do
    state = update_peer(state, remote_id, &%{&1 | phase: :handshaking})
    {:noreply, state}
  end

  def handle_info({:peer_engine_mismatch, remote_id}, state) do
    state = %{
      state
      | engine_mismatch: true,
        rejected: state.rejected + 1,
        present: MapSet.delete(state.present, remote_id),
        peers: Map.delete(state.peers, remote_id)
    }

    notify(state, {:mesh_engine_mismatch, remote_id})
    emit_state(state)
    {:noreply, state}
  end

  def handle_info({:peer_rejected, _remote_id, _reason}, state) do
    state = %{state | rejected: state.rejected + 1}
    emit_state(state)
    {:noreply, state}
  end

  def handle_info({:peer_sync_sent, _remote_id, stats}, state) do
    sync = %{
      requests: state.sync.requests + 1,
      sent_manifests: state.sync.sent_manifests + stats.manifests,
      sent_results: state.sync.sent_results + stats.results
    }

    state = %{state | sync: sync}
    emit_state(state)
    {:noreply, state}
  end

  def handle_info({:peer_sync_chunk, remote_id, _remote_hello, messages}, state) do
    {:noreply, apply_sync(state, remote_id, messages)}
  end

  def handle_info({:peer_sync_complete, remote_id, remote_hello, messages}, state) do
    state = apply_sync(state, remote_id, messages)

    now = System.monotonic_time(:millisecond)
    workers = remote_hello["workers"]

    state =
      update_peer(state, remote_id, fn info ->
        %{
          info
          | phase: :ready,
            hello: remote_hello,
            rates: List.duplicate(0, workers),
            last_seen: now
        }
      end)

    {presence, state} = presence_message(state)

    case Map.get(state.peers, remote_id) do
      %{pid: pid} -> Peer.send_message(pid, presence)
      _ -> :ok
    end

    notify(state, {:mesh_sync_batch, remote_id})
    emit_state(state)
    notify(state, {:mesh_peer_ready, remote_id})
    :erlang.garbage_collect(self())
    {:noreply, state}
  end

  def handle_info({:peer_message, remote_id, message, received_at}, state) do
    case Map.get(state.peers, remote_id) do
      %{phase: :ready, hello: remote_hello} ->
        next = apply_live_message(state, remote_id, remote_hello, message, received_at)

        emit_state(next)
        {:noreply, next}

      _ ->
        next = %{state | rejected: state.rejected + 1}
        emit_state(next)
        {:noreply, next}
    end
  end

  def handle_info({:peer_closed, remote_id, pid}, state) do
    peers =
      case Map.get(state.peers, remote_id) do
        %{pid: ^pid} -> Map.delete(state.peers, remote_id)
        _ -> state.peers
      end

    state = %{state | peers: peers}
    notify(state, {:mesh_peer_closed, remote_id})
    emit_state(state)
    {:noreply, state}
  end

  @impl true
  def terminate(_reason, state) do
    cancel_timer(state.heartbeat_timer)
    cancel_timer(state.reconcile_timer)
    cancel_timer(state.reconnect_timer)
    cancel_timer(state.presence_timer)

    if state.socket, do: state.signaling_driver.close(state.socket)

    for {_remote_id, %{pid: pid}} <- state.peers do
      _ = PeerSupervisor.stop_peer(state.peer_supervisor, pid)
    end

    :ok
  end

  # --- Helpers ---

  defp reconcile(%{joined: false} = state), do: state

  defp reconcile(state) do
    Enum.reduce(state.present, state, fn remote_id, acc ->
      if acc.peer_id < remote_id and not Map.has_key?(acc.peers, remote_id) do
        {_pid, next} = ensure_peer(acc, remote_id, true)
        next
      else
        acc
      end
    end)
  end

  defp ensure_peer(state, remote_id, initiate) do
    case Map.get(state.peers, remote_id) do
      %{pid: pid} ->
        {pid, state}

      nil ->
        opts = [
          mesh_pid: self(),
          replica: state.replica,
          local_id: state.peer_id,
          remote_id: remote_id,
          hello: state.hello,
          initiate: initiate,
          driver: state.peer_driver,
          ice_servers: state.ice_servers
        ]

        case PeerSupervisor.start_peer(state.peer_supervisor, opts) do
          {:ok, pid} ->
            info = %{pid: pid, phase: :negotiating, hello: nil, rates: [], last_seen: 0}
            {pid, put_in(state.peers[remote_id], info)}

          {:error, _reason} ->
            {nil, state}
        end
    end
  end

  defp apply_sync(state, remote_id, messages) do
    rejected =
      state.replica
      |> Replica.apply_sync(messages, remote_id)
      |> Enum.count(&match?({:error, _}, &1))

    %{state | rejected: state.rejected + rejected}
  end

  defp apply_live_message(state, remote_id, remote_hello, message, received_at) do
    case message["type"] do
      type when type in ["blob_request", "blob_part"] ->
        notify(state, {:mesh_blob_message, remote_id, message})
        state

      "presence" ->
        if message["peer_id"] == remote_id and
             length(message["slot_sims_per_sec_milli"]) == remote_hello["workers"] do
          now = System.monotonic_time(:millisecond)

          next =
            update_peer(state, remote_id, fn info ->
              %{info | rates: message["slot_sims_per_sec_milli"], last_seen: now}
            end)

          next
        else
          %{state | rejected: state.rejected + 1}
        end

      type ->
        direct? = type in ["claim", "gradient_result"]

        if direct? and message["peer_id"] != remote_id do
          %{state | rejected: state.rejected + 1}
        else
          case Replica.apply_message(state.replica, message, received_at) do
            {:ok, outcome} when outcome in [:applied, :reissued] ->
              if not direct?, do: do_broadcast(state, message, remote_id, received_at)
              state

            {:ok, _outcome} ->
              state

            {:error, _reason} ->
              %{state | rejected: state.rejected + 1}
          end
        end
    end
  end

  defp do_broadcast(state, message, source_remote_id, now_ms \\ System.system_time(:millisecond)) do
    expires_at =
      if message["type"] in ["claim", "gradient_batch"],
        do: now_ms + message["ttl_ms"],
        else: nil

    for {remote_id, %{pid: pid}} <- state.peers, remote_id != source_remote_id do
      Peer.send_message(pid, message, expires_at)
    end
  end

  defp update_peer(state, remote_id, fun) do
    case Map.fetch(state.peers, remote_id) do
      {:ok, info} -> put_in(state.peers[remote_id], fun.(info))
      :error -> state
    end
  end

  defp send_engine_update(state, version, updating?) do
    message =
      JSON.encode!(%{
        "type" => "engine_update",
        "engine_version" => version,
        "updating" => updating?
      })

    state.signaling_driver.send_text(state.socket, message)
  end

  defp notify(state, event) do
    if state.notify_pid, do: send(state.notify_pid, event)
    if state.on_event, do: state.on_event.(event)
    :ok
  end

  defp emit_state(%{on_event: nil}), do: :ok

  defp emit_state(state) do
    now_ms = System.monotonic_time(:millisecond)
    ready_ids = for {id, %{phase: :ready}} <- state.peers, do: id
    compute = compute_peers(state, now_ms)

    state.on_event.(
      {:mesh_state,
       %{
         "joined" => state.joined,
         "ready" => Enum.sort(ready_ids),
         "computePeers" => compute,
         "rejected" => state.rejected,
         "engineMismatch" => state.engine_mismatch,
         "updatingPeers" => state.updating_peers,
         "sync" => %{
           "requests" => state.sync.requests,
           "sentManifests" => state.sync.sent_manifests,
           "sentResults" => state.sync.sent_results
         }
       }}
    )
  end

  defp compute_peers(state, now_ms) do
    state.peers
    |> Enum.flat_map(fn
      {remote_id,
       %{phase: :ready, hello: %{"workers" => workers} = hello, last_seen: seen, rates: rates}}
      when workers > 0 and now_ms - seen <= state.presence_timeout_ms ->
        [
          %{
            "peerId" => remote_id,
            "runtime" => hello["runtime"],
            "engineVersion" => hello["engine_version"],
            "workers" => workers,
            "slotSimsPerSec" => Enum.map(rates, &(&1 / 1000))
          }
        ]

      _ ->
        []
    end)
  end

  defp compute_peer_ids(state, now_ms) do
    state
    |> compute_peers(now_ms)
    |> Enum.map(& &1["peerId"])
    |> Enum.sort()
  end

  defp current_rates(state) do
    now = state.now_fun.()
    cutoff = now - 60_000
    workers = Map.get(state.hello, "workers", 0)

    slots = if workers > 0, do: 0..(workers - 1), else: []

    {rates, completions} =
      Enum.map_reduce(slots, state.completions, fn slot, entries_by_slot ->
        entries = Map.get(entries_by_slot, slot, [])
        active = Enum.filter(entries, fn {at, _count} -> at > cutoff end)
        runs = Enum.reduce(active, 0, fn {_at, count}, total -> total + count end)
        {round(runs * 1000 / 60), Map.put(entries_by_slot, slot, active)}
      end)

    {rates, %{state | completions: completions}}
  end

  defp presence_message(state) do
    {rates, state} = current_rates(state)

    {:ok, presence} =
      Protocol.wire_message("presence", %{
        "peer_id" => state.peer_id,
        "slot_sims_per_sec_milli" => rates
      })

    {presence, state}
  end

  defp cancel_timer(nil), do: :ok
  defp cancel_timer(ref), do: Process.cancel_timer(ref)
end
