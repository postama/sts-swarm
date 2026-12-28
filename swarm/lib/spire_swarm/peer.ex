defmodule SpireSwarm.Peer.Driver do
  @moduledoc """
  Behaviour abstracting the underlying WebRTC RTCPeerConnection + RTCDataChannel
  so `SpireSwarm.Peer` runs identically in Popcorn (browser) and in native `mix test`.
  """

  @callback open(peer_pid :: pid(), opts :: map()) :: {:ok, handle :: term()} | {:error, term()}
  @callback create_offer(handle :: term()) :: :ok | {:error, term()}
  @callback receive_signal(handle :: term(), signal :: map()) :: :ok | {:error, term()}
  @callback send_data(handle :: term(), json :: String.t()) :: :ok | {:error, term()}
  @callback close(handle :: term()) :: :ok
end

defmodule SpireSwarm.Peer.BrowserDriver do
  @moduledoc false
  @behaviour SpireSwarm.Peer.Driver

  alias SpireSwarm.Transport

  @open_js """
  async ({ target, remoteId, iceServers, initiate }, { send }) => {
    const resolvedIce = globalThis.__spireOtpGetIceServers
      ? await globalThis.__spireOtpGetIceServers()
      : iceServers;
    const connection = new RTCPeerConnection({ iceServers: resolvedIce ?? [] });
    const state = { connection, channel: null, pendingIce: [], remoteId };
    globalThis.__spireOtpPeers ??= new Map();
    globalThis.__spireOtpPeers.set(remoteId, state);

    const cleanup = () => {
      if (globalThis.__spireOtpPeers?.get(remoteId) === state) {
        globalThis.__spireOtpPeers.delete(remoteId);
      }
      try { state.channel?.close(); } catch {}
      try { state.connection.close(); } catch {}
    };

    const bindChannel = (channel) => {
      state.channel = channel;
      channel.onmessage = ({ data }) => {
        if (typeof data === "string" && (data.includes('"blob_part"') || data.includes('"blob_request"'))) {
          try {
            const parsed = JSON.parse(data);
            if (parsed?.type === "blob_part" || parsed?.type === "blob_request") {
              globalThis.__spireOtpBlobHandler?.({ remoteId, channel }, parsed);
              return;
            }
          } catch {}
        }
        send(target, ["rtc_message", data]);
      };
      channel.onclose = () => send(target, ["rtc_close"]);
      const announce = () => send(target, ["rtc_open"]);
      channel.onopen = announce;
      if (channel.readyState === "open") announce();
    };

    connection.onicecandidate = ({ candidate }) => {
      if (candidate) send(target, ["rtc_local_signal", { candidate: candidate.toJSON() }]);
    };
    connection.onconnectionstatechange = () => {
      if (connection.connectionState === "failed" || connection.connectionState === "closed") {
        send(target, ["rtc_close"]);
      }
    };
    connection.ondatachannel = ({ channel }) => bindChannel(channel);
    if (initiate) bindChannel(connection.createDataChannel("spire-swarm-v3"));

    return new TrackedValue(state, cleanup);
  }
  """

  @offer_js """
  async ({ handle, target }, { send }) => {
    const { connection } = handle;
    await connection.setLocalDescription(await connection.createOffer());
    await send(target, ["rtc_local_signal", { description: connection.localDescription.toJSON() }]);
    return true;
  }
  """

  @signal_js """
  async ({ handle, signal, target }, { send }) => {
    const { connection, pendingIce } = handle;
    if (signal.description) {
      await connection.setRemoteDescription(signal.description);
      for (const ice of pendingIce.splice(0)) await connection.addIceCandidate(ice);
      if (signal.description.type === "offer") {
        await connection.setLocalDescription(await connection.createAnswer());
        await send(target, ["rtc_local_signal", { description: connection.localDescription.toJSON() }]);
      }
    } else if (signal.candidate) {
      if (connection.remoteDescription) await connection.addIceCandidate(signal.candidate);
      else pendingIce.push(signal.candidate);
    }
    return true;
  }
  """

  @send_js """
  ({ handle, json }) => {
    if (handle.channel && handle.channel.readyState === "open") {
      handle.channel.send(json);
      return true;
    }
    return false;
  }
  """

  @close_js """
  ({ handle }) => {
    if (globalThis.__spireOtpPeers?.get(handle.remoteId) === handle) {
      globalThis.__spireOtpPeers.delete(handle.remoteId);
    }
    try { handle.channel?.close(); } catch {}
    try { handle.connection.close(); } catch {}
    return true;
  }
  """

  @impl true
  def open(peer_pid, %{remote_id: remote_id, ice_servers: ice_servers, initiate: initiate}) do
    Transport.run_js(@open_js, %{
      target: peer_pid,
      remoteId: remote_id,
      iceServers: ice_servers,
      initiate: initiate
    })
  end

  @impl true
  def create_offer(handle) do
    case Transport.run_js(@offer_js, %{handle: handle, target: self()}) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  def receive_signal(handle, signal) do
    case Transport.run_js(@signal_js, %{handle: handle, signal: signal, target: self()}) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  def send_data(handle, json) do
    case Transport.run_js(@send_js, %{handle: handle, json: json}) do
      {:ok, true} -> :ok
      {:ok, false} -> {:error, :channel_not_open}
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  def close(handle) do
    _ = Transport.run_js(@close_js, %{handle: handle})
    :ok
  end
end

defmodule SpireSwarm.Peer do
  @moduledoc """
  Supervised per-peer connection state machine:
  `:negotiating` -> `:handshaking` -> `:syncing` -> `:ready`.

  Replaces the imperative `RtcRoom.#peers` + `MeshRoom.#peers` promise chains,
  glare flags, and timeout maps with a single isolated OTP process per remote peer.
  """

  use GenServer

  alias SpireSwarm.Protocol
  alias SpireSwarm.Replica

  @negotiation_timeout_ms 18_000
  @sync_timeout_ms 15_000
  @max_sync_messages 65_536
  @sync_chunk_size 64

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts)
  end

  def signal(pid, signal_payload) do
    GenServer.cast(pid, {:remote_signal, signal_payload})
  end

  def send_message(pid, message, expires_at \\ nil) do
    GenServer.cast(pid, {:outgoing, message, expires_at})
  end

  def status(pid) do
    GenServer.call(pid, :status)
  end

  @impl true
  def init(opts) do
    Process.flag(:fullsweep_after, 20)
    mesh_pid = Keyword.fetch!(opts, :mesh_pid)
    replica = Keyword.fetch!(opts, :replica)
    local_id = Keyword.fetch!(opts, :local_id)
    remote_id = Keyword.fetch!(opts, :remote_id)
    hello = Keyword.fetch!(opts, :hello)
    initiate = Keyword.get(opts, :initiate, false)
    driver = Keyword.get(opts, :driver, SpireSwarm.Peer.BrowserDriver)
    ice_servers = Keyword.get(opts, :ice_servers, [])
    negotiation_timeout_ms = Keyword.get(opts, :negotiation_timeout_ms, @negotiation_timeout_ms)
    sync_timeout_ms = Keyword.get(opts, :sync_timeout_ms, @sync_timeout_ms)
    rates_fun = Keyword.get(opts, :rates_fun, fn -> [] end)

    case driver.open(self(), %{
           local_id: local_id,
           remote_id: remote_id,
           ice_servers: ice_servers,
           initiate: initiate
         }) do
      {:ok, handle} ->
        neg_timer = Process.send_after(self(), :negotiation_timeout, negotiation_timeout_ms)

        state = %{
          mesh_pid: mesh_pid,
          replica: replica,
          local_id: local_id,
          remote_id: remote_id,
          local_hello: hello,
          remote_hello: nil,
          driver: driver,
          handle: handle,
          phase: :negotiating,
          offering: initiate,
          ignoring_offer: false,
          sent_delta: false,
          outgoing_sync: nil,
          pending_sync: nil,
          pending_sync_count: 0,
          total_sync_count: 0,
          neg_timer: neg_timer,
          sync_timer: nil,
          sync_timeout_ms: sync_timeout_ms,
          rates_fun: rates_fun
        }

        if initiate do
          case driver.create_offer(handle) do
            :ok -> {:ok, state}
            {:error, reason} -> {:stop, reason}
          end
        else
          {:ok, state}
        end

      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def handle_call(:status, _from, state) do
    reply = %{
      remote_id: state.remote_id,
      phase: state.phase,
      sent_delta: state.sent_delta,
      remote_hello: state.remote_hello
    }

    {:reply, reply, state}
  end

  @impl true
  def handle_cast({:remote_signal, signal}, state) do
    desc_type = get_in(signal, ["description", "type"])

    cond do
      desc_type == "offer" and state.phase == :negotiating and state.offering and
          state.local_id < state.remote_id ->
        # Glare: lower peer ID keeps its outgoing offer and ignores remote offer
        {:noreply, %{state | ignoring_offer: true}}

      desc_type == "offer" and (state.phase != :negotiating or state.offering) ->
        # Glare or renegotiation: higher peer ID drops and lets mesh restart as responder
        send(state.mesh_pid, {:peer_glare_drop, state.remote_id, signal})
        {:stop, :normal, state}

      state.ignoring_offer and desc_type == nil ->
        # Ignore ICE candidates belonging to the ignored offer
        {:noreply, state}

      true ->
        state = %{state | ignoring_offer: false}

        case state.driver.receive_signal(state.handle, signal) do
          :ok ->
            offering = if desc_type != nil, do: false, else: state.offering
            {:noreply, %{state | offering: offering}}

          {:error, _reason} ->
            {:stop, :normal, state}
        end
    end
  end

  def handle_cast({:outgoing, message, expires_at}, state) do
    cond do
      state.sent_delta ->
        _ = send_wire(state, message, expires_at)
        {:noreply, state}

      is_list(state.outgoing_sync) ->
        if length(state.outgoing_sync) >= @max_sync_messages do
          {:stop, :normal, state}
        else
          {:noreply, %{state | outgoing_sync: [{message, expires_at} | state.outgoing_sync]}}
        end

      true ->
        {:noreply, state}
    end
  end

  # Browser events delivered via Popcorn.JS `{:wasm, ...}` or direct driver messages
  @impl true
  def handle_info({:wasm, ["rtc_local_signal", signal]}, state),
    do: handle_info({:rtc_local_signal, signal}, state)

  def handle_info({:wasm, ["rtc_open"]}, state),
    do: handle_info(:rtc_open, state)

  def handle_info({:wasm, ["rtc_message", data]}, state),
    do: handle_info({:rtc_message, data}, state)

  def handle_info({:wasm, ["rtc_close"]}, state),
    do: handle_info(:rtc_close, state)

  def handle_info({:rtc_local_signal, signal}, state) do
    send(state.mesh_pid, {:peer_signal, state.remote_id, signal})
    {:noreply, state}
  end

  def handle_info(:rtc_open, %{phase: :negotiating} = state) do
    cancel_timer(state.neg_timer)
    sync_timer = Process.send_after(self(), :sync_timeout, state.sync_timeout_ms)
    state = %{state | phase: :handshaking, neg_timer: nil, sync_timer: sync_timer}

    case send_wire(state, state.local_hello, nil) do
      :ok ->
        send(state.mesh_pid, {:peer_open, state.remote_id})
        {:noreply, state}

      {:error, _} ->
        {:stop, :normal, state}
    end
  end

  def handle_info(:rtc_open, state), do: {:noreply, state}

  def handle_info({:rtc_message, raw_json}, state) do
    case decode_and_check_hello(raw_json, state) do
      {:engine_mismatch} ->
        send(state.mesh_pid, {:peer_engine_mismatch, state.remote_id})
        {:stop, :normal, state}

      {:error, reason} ->
        send(state.mesh_pid, {:peer_rejected, state.remote_id, reason})
        {:noreply, state}

      {:ok, message} ->
        state = maybe_refresh_sync_timer(state, message)
        handle_protocol_message(message, state)
    end
  end

  def handle_info(:rtc_close, state) do
    {:stop, :normal, state}
  end

  def handle_info(:negotiation_timeout, %{phase: :negotiating} = state) do
    {:stop, :normal, state}
  end

  def handle_info(:negotiation_timeout, state), do: {:noreply, state}

  def handle_info(:sync_timeout, %{phase: phase} = state)
      when phase in [:handshaking, :syncing] do
    {:stop, :normal, state}
  end

  def handle_info(:sync_timeout, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state) do
    cancel_timer(state.neg_timer)
    cancel_timer(state.sync_timer)
    state.driver.close(state.handle)
    send(state.mesh_pid, {:peer_closed, state.remote_id, self()})
    :ok
  end

  # --- Protocol handling ---

  defp decode_and_check_hello(raw_json, state) do
    expected_ev = state.local_hello["engine_version"]

    case JSON.decode(raw_json) do
      {:ok, %{"type" => "hello", "engine_version" => ev}} when ev != expected_ev ->
        {:engine_mismatch}

      {:ok, decoded} ->
        Protocol.validate(decoded)

      {:error, _} ->
        {:error, :invalid_json}
    end
  end

  defp maybe_refresh_sync_timer(state, %{"type" => "sync_done"}) do
    cancel_timer(state.sync_timer)
    %{state | sync_timer: nil}
  end

  defp maybe_refresh_sync_timer(%{phase: phase} = state, _message)
       when phase in [:handshaking, :syncing] do
    cancel_timer(state.sync_timer)
    %{state | sync_timer: Process.send_after(self(), :sync_timeout, state.sync_timeout_ms)}
  end

  defp maybe_refresh_sync_timer(state, _message), do: state

  defp handle_protocol_message(%{"type" => "hello"} = hello, %{phase: :handshaking} = state) do
    if hello["peer_id"] != state.remote_id do
      send(state.mesh_pid, {:peer_rejected, state.remote_id, :unexpected_hello})
      {:stop, :normal, state}
    else
      inv = Replica.inventory(state.replica)
      :ok = send_wire(state, inv, nil)

      {:noreply,
       %{
         state
         | phase: :syncing,
           remote_hello: hello,
           pending_sync: [],
           pending_sync_count: 0,
           total_sync_count: 0
       }}
    end
  end

  defp handle_protocol_message(
         %{"type" => "sync"} = sync,
         %{remote_hello: remote_hello, sent_delta: false, outgoing_sync: nil} = state
       )
       when remote_hello != nil do
    state = %{state | outgoing_sync: []}

    case send_sync_delta(state, sync) do
      {:ok, next_state, stats} ->
        send(state.mesh_pid, {:peer_sync_sent, state.remote_id, stats})
        {:noreply, next_state}

      {:error, reason} ->
        send(state.mesh_pid, {:peer_rejected, state.remote_id, reason})
        {:stop, :normal, state}
    end
  end

  defp handle_protocol_message(
         %{"type" => "sync_done"},
         %{phase: :syncing, pending_sync: pending} = state
       )
       when is_list(pending) and (state.sent_delta or is_list(state.outgoing_sync)) do
    ordered = Enum.reverse(pending)
    send(state.mesh_pid, {:peer_sync_complete, state.remote_id, state.remote_hello, ordered})
    :erlang.garbage_collect(self())

    {:noreply, %{state | phase: :ready, pending_sync: nil, pending_sync_count: 0}}
  end

  defp handle_protocol_message(message, %{phase: :syncing, pending_sync: pending} = state)
       when is_list(pending) do
    if state.total_sync_count >= @max_sync_messages do
      send(state.mesh_pid, {:peer_rejected, state.remote_id, :sync_batch_too_large})
      {:stop, :normal, state}
    else
      received_at = System.system_time(:millisecond)
      next_pending = [{message, received_at} | pending]
      next_count = state.pending_sync_count + 1
      next_total = state.total_sync_count + 1

      if next_count >= @sync_chunk_size do
        send(
          state.mesh_pid,
          {:peer_sync_chunk, state.remote_id, state.remote_hello, Enum.reverse(next_pending)}
        )

        {:noreply,
         %{state | pending_sync: [], pending_sync_count: 0, total_sync_count: next_total}}
      else
        {:noreply,
         %{
           state
           | pending_sync: next_pending,
             pending_sync_count: next_count,
             total_sync_count: next_total
         }}
      end
    end
  end

  defp handle_protocol_message(message, %{phase: :ready} = state) do
    received_at = System.system_time(:millisecond)
    send(state.mesh_pid, {:peer_message, state.remote_id, message, received_at})
    {:noreply, state}
  end

  defp handle_protocol_message(_message, state) do
    send(state.mesh_pid, {:peer_rejected, state.remote_id, :unexpected_message})
    {:stop, :normal, state}
  end

  defp send_sync_delta(state, sync) do
    with {:ok, stats} <- stream_sync_delta(state, sync, nil, %{manifests: 0, results: 0}) do
      now = System.system_time(:millisecond)

      # Forward active leases with remaining TTL
      for lease <- Replica.active_leases(state.replica, now) do
        {expires_at, claim} = Map.pop!(lease, "expires_at")
        _ = send_wire(state, claim, expires_at)
      end

      {:ok, sync_done} = Protocol.wire_message("sync_done", %{})
      :ok = send_wire(state, sync_done, nil)

      {:ok, presence} =
        Protocol.wire_message("presence", %{
          "peer_id" => state.local_id,
          "slot_sims_per_sec_milli" => state.rates_fun.()
        })

      :ok = send_wire(state, presence, nil)

      for {queued_msg, queued_exp} <- Enum.reverse(state.outgoing_sync) do
        _ = send_wire(state, queued_msg, queued_exp)
      end

      :erlang.garbage_collect(self())
      {:ok, %{state | outgoing_sync: nil, sent_delta: true}, stats}
    end
  end

  defp stream_sync_delta(state, sync, cursor, stats) do
    case Replica.delta_chunk(state.replica, sync, cursor, @sync_chunk_size) do
      {:ok, messages, next_cursor} ->
        stats =
          Enum.reduce(messages, stats, fn msg, acc ->
            :ok = send_wire(state, msg, nil)

            case msg["type"] do
              "manifest" -> %{acc | manifests: acc.manifests + 1}
              "result" -> %{acc | results: acc.results + 1}
              _ -> acc
            end
          end)

        if next_cursor == nil do
          {:ok, stats}
        else
          stream_sync_delta(state, sync, next_cursor, stats)
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp send_wire(state, message, nil) do
    with {:ok, json} <- Protocol.encode(message) do
      state.driver.send_data(state.handle, json)
    end
  end

  defp send_wire(state, %{"type" => "claim"} = claim, expires_at) when is_integer(expires_at) do
    now = System.system_time(:millisecond)
    ttl_ms = min(Protocol.max_lease_ms(), expires_at - now)

    if ttl_ms > 0 do
      send_wire(state, Map.put(claim, "ttl_ms", ttl_ms), nil)
    else
      :ok
    end
  end

  defp send_wire(state, %{"type" => "gradient_batch"} = batch, expires_at)
       when is_integer(expires_at) do
    # The TTL is signed, so the send queue may drop the batch but cannot shorten it.
    if System.system_time(:millisecond) < expires_at, do: send_wire(state, batch, nil), else: :ok
  end

  defp send_wire(state, message, _expires_at), do: send_wire(state, message, nil)

  defp cancel_timer(nil), do: :ok
  defp cancel_timer(ref), do: Process.cancel_timer(ref)
end
