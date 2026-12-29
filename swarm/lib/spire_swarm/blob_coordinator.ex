defmodule SpireSwarm.BlobCoordinator do
  @moduledoc """
  OTP control-plane coordinator for peer-to-peer content-addressed blob transfers.

  Manages waiter deduplication, per-waiter start vs. transfer deadlines, 2 s
  stall rotation, and peer-disconnect failover while keeping raw `Uint8Array`
  chunk reassembly, SHA-256 verification, and IndexedDB writes in JavaScript.
  """

  use GenServer

  alias SpireSwarm.Transport

  @default_name :spire_swarm_blob_coordinator
  @transfer_timeout_ms 60_000
  @stall_timeout_ms 2_000
  @max_cursors 256

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)

    if name do
      GenServer.start_link(__MODULE__, init_opts, name: name)
    else
      GenServer.start_link(__MODULE__, init_opts)
    end
  end

  @doc """
  Blocks until the JS data-plane reports `complete/2` for `digest` or the
  caller's deadline expires.
  """
  def fetch(coordinator, digest, opts \\ []) do
    start_timeout_ms = Keyword.get(opts, :start_timeout_ms, @transfer_timeout_ms)
    call_timeout = Keyword.get(opts, :call_timeout, :infinity)
    GenServer.call(coordinator, {:fetch, digest, start_timeout_ms}, call_timeout)
  end

  def part_progress(coordinator, digest, peer_id) do
    GenServer.cast(coordinator, {:part_progress, digest, peer_id})
  end

  def complete(coordinator, digest) do
    GenServer.cast(coordinator, {:complete, digest})
  end

  def update_peers(coordinator, peer_ids) when is_list(peer_ids) do
    GenServer.cast(coordinator, {:update_peers, peer_ids})
  end

  def peer_disconnected(coordinator, peer_id) do
    GenServer.cast(coordinator, {:peer_disconnected, peer_id})
  end

  def pending_digests(coordinator) do
    GenServer.call(coordinator, :pending_digests)
  end

  # --- GenServer callbacks ---

  @impl true
  def init(opts) do
    default_request = fn peer_id, digest ->
      Transport.send_event(%{
        "event" => "blob_request",
        "peer_id" => peer_id,
        "digest" => digest
      })
    end

    state = %{
      peers_fun: Keyword.get(opts, :peers_fun, fn -> [] end),
      peer_ids: nil,
      request_fun: Keyword.get(opts, :request_fun, default_request),
      stall_timeout_ms: Keyword.get(opts, :stall_timeout_ms, @stall_timeout_ms),
      transfer_timeout_ms: Keyword.get(opts, :transfer_timeout_ms, @transfer_timeout_ms),
      max_cursors: Keyword.get(opts, :max_cursors, @max_cursors),
      pending: %{},
      cursors: %{},
      cursor_seq: 0
    }

    {:ok, state}
  end

  @impl true
  def handle_call(["fetch", digest, start_timeout_ms], from, state) do
    handle_call({:fetch, digest, start_timeout_ms}, from, state)
  end

  def handle_call(["reset"], _from, state) do
    for {_digest, transfer} <- state.pending do
      cancel_timer(transfer.stall_timer)

      for waiter <- transfer.waiters do
        cancel_timer(waiter.deadline_timer)
        GenServer.reply(waiter.from, {:error, :closed})
      end
    end

    {:reply, %{"ok" => true}, %{state | pending: %{}, cursors: %{}, cursor_seq: 0}}
  end

  def handle_call({:fetch, digest, start_timeout_ms}, from, state) do
    {transfer, state} =
      case Map.fetch(state.pending, digest) do
        {:ok, existing} ->
          {existing, state}

        :error ->
          {saved_cursor, cursors} = Map.pop(state.cursors, digest)
          initial_tried = if saved_cursor, do: saved_cursor.tried, else: MapSet.new()

          fresh = %{
            peer_id: nil,
            tried: initial_tried,
            started: false,
            stall_timer: nil,
            waiters: []
          }

          rotated = rotate(fresh, digest, state)
          state = %{state | cursors: cursors}
          {rotated, put_in(state.pending[digest], rotated)}
      end

    waiter_ref = make_ref()

    effective_timeout =
      if transfer.started, do: state.transfer_timeout_ms, else: start_timeout_ms

    deadline_timer =
      Process.send_after(self(), {:waiter_timeout, digest, waiter_ref}, effective_timeout)

    waiter = %{
      ref: waiter_ref,
      from: from,
      deadline_timer: deadline_timer
    }

    updated = %{transfer | waiters: [waiter | transfer.waiters]}
    {:noreply, put_in(state.pending[digest], updated)}
  end

  def handle_call(:pending_digests, _from, state) do
    {:reply, Map.keys(state.pending) |> Enum.sort(), state}
  end

  @impl true
  def handle_cast({:update_peers, peer_ids}, state) when is_list(peer_ids) do
    state = %{state | peer_ids: peer_ids}

    pending =
      Map.new(state.pending, fn {digest, transfer} ->
        transfer = %{transfer | tried: MapSet.intersection(transfer.tried, MapSet.new(peer_ids))}

        if transfer.peer_id in peer_ids do
          {digest, transfer}
        else
          cancel_timer(transfer.stall_timer)
          unassigned = %{transfer | peer_id: nil, stall_timer: nil}
          next = if peer_ids == [], do: unassigned, else: rotate(unassigned, digest, state)
          {digest, next}
        end
      end)

    {:noreply, %{state | pending: pending}}
  end

  def handle_cast(["part_progress", digest, peer_id], state) do
    handle_cast({:part_progress, digest, peer_id}, state)
  end

  def handle_cast(["complete", digest], state) do
    handle_cast({:complete, digest}, state)
  end

  def handle_cast({:part_progress, digest, peer_id}, state) do
    case Map.fetch(state.pending, digest) do
      {:ok, %{peer_id: ^peer_id} = transfer} ->
        cancel_timer(transfer.stall_timer)
        stall_timer = Process.send_after(self(), {:stall, digest}, state.stall_timeout_ms)

        waiters =
          if not transfer.started do
            Enum.map(transfer.waiters, fn waiter ->
              cancel_timer(waiter.deadline_timer)

              timer =
                Process.send_after(
                  self(),
                  {:waiter_timeout, digest, waiter.ref},
                  state.transfer_timeout_ms
                )

              %{waiter | deadline_timer: timer}
            end)
          else
            transfer.waiters
          end

        updated = %{transfer | started: true, stall_timer: stall_timer, waiters: waiters}
        {:noreply, put_in(state.pending[digest], updated)}

      _ ->
        {:noreply, state}
    end
  end

  def handle_cast({:complete, digest}, state) do
    case Map.pop(state.pending, digest) do
      {nil, _} ->
        {:noreply, state}

      {transfer, pending} ->
        cancel_timer(transfer.stall_timer)

        for waiter <- transfer.waiters do
          cancel_timer(waiter.deadline_timer)
          GenServer.reply(waiter.from, :ok)
        end

        {:noreply, %{state | pending: pending, cursors: Map.delete(state.cursors, digest)}}
    end
  end

  def handle_cast(["hash_mismatch", digest], state) do
    case Map.fetch(state.pending, digest) do
      {:ok, transfer} ->
        rotated = rotate(transfer, digest, state)
        {:noreply, put_in(state.pending[digest], rotated)}

      :error ->
        {:noreply, state}
    end
  end

  def handle_cast({:peer_disconnected, peer_id}, state) do
    peer_ids =
      if is_list(state.peer_ids), do: List.delete(state.peer_ids, peer_id), else: state.peer_ids

    state = %{state | peer_ids: peer_ids}

    pending =
      Map.new(state.pending, fn {digest, transfer} ->
        transfer = %{transfer | tried: MapSet.delete(transfer.tried, peer_id)}

        if transfer.peer_id == peer_id do
          {digest, rotate(transfer, digest, state)}
        else
          {digest, transfer}
        end
      end)

    cursors =
      Map.new(state.cursors, fn {digest, cursor} ->
        {digest, %{cursor | tried: MapSet.delete(cursor.tried, peer_id)}}
      end)

    {:noreply, %{state | pending: pending, cursors: cursors}}
  end

  @impl true
  def handle_info({:stall, digest}, state) do
    case Map.fetch(state.pending, digest) do
      {:ok, transfer} ->
        rotated = rotate(transfer, digest, state)
        {:noreply, put_in(state.pending[digest], rotated)}

      :error ->
        {:noreply, state}
    end
  end

  def handle_info({:waiter_timeout, digest, waiter_ref}, state) do
    case Map.fetch(state.pending, digest) do
      {:ok, transfer} ->
        {timed_out, remaining} = Enum.split_with(transfer.waiters, &(&1.ref == waiter_ref))

        for waiter <- timed_out do
          GenServer.reply(waiter.from, {:error, :timeout})
        end

        if remaining == [] do
          cancel_timer(transfer.stall_timer)
          state = save_cursor(state, digest, transfer.tried)
          {:noreply, %{state | pending: Map.delete(state.pending, digest)}}
        else
          {:noreply, put_in(state.pending[digest], %{transfer | waiters: remaining})}
        end

      :error ->
        {:noreply, state}
    end
  end

  @impl true
  def terminate(_reason, state) do
    for {_digest, transfer} <- state.pending do
      cancel_timer(transfer.stall_timer)

      for waiter <- transfer.waiters do
        cancel_timer(waiter.deadline_timer)
        GenServer.reply(waiter.from, {:error, :closed})
      end
    end

    :ok
  end

  # --- Helpers ---

  defp rotate(transfer, digest, state) do
    cancel_timer(transfer.stall_timer)
    peers = if is_list(state.peer_ids), do: state.peer_ids, else: state.peers_fun.()

    {peer_id, tried} =
      case Enum.find(peers, &(not MapSet.member?(transfer.tried, &1))) do
        nil ->
          case peers do
            [first | _] -> {first, MapSet.new([first])}
            [] -> {nil, MapSet.new()}
          end

        candidate ->
          {candidate, MapSet.put(transfer.tried, candidate)}
      end

    stall_timer = Process.send_after(self(), {:stall, digest}, state.stall_timeout_ms)
    if peer_id, do: state.request_fun.(peer_id, digest)

    %{transfer | peer_id: peer_id, tried: tried, stall_timer: stall_timer}
  end

  defp save_cursor(state, digest, tried) do
    if MapSet.size(tried) == 0 or state.max_cursors <= 0 do
      state
    else
      seq = state.cursor_seq + 1
      cursors = Map.put(state.cursors, digest, %{tried: tried, order: seq})

      cursors =
        if map_size(cursors) > state.max_cursors do
          {oldest_digest, _} = Enum.min_by(cursors, fn {_d, %{order: order}} -> order end)
          Map.delete(cursors, oldest_digest)
        else
          cursors
        end

      %{state | cursors: cursors, cursor_seq: seq}
    end
  end

  defp cancel_timer(nil), do: :ok
  defp cancel_timer(ref), do: Process.cancel_timer(ref)
end
