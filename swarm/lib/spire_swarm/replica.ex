defmodule SpireSwarm.Replica do
  @moduledoc """
  Authoritative in-memory replica of a swarm room's manifests, signed
  lifecycles, relative-TTL chunk leases, results, and training reports.

  Serializes all state mutations through a single OTP GenServer process and
  computes Protocol v3 anti-entropy `inventory/1` and `delta/2`.
  """

  use GenServer

  alias SpireSwarm.EngineVersion
  alias SpireSwarm.Protocol

  defmodule Entry do
    @moduledoc false
    defstruct [:manifest, :lifecycle, :training, leases: %{}, results: %{}]
  end

  @default_name :spire_swarm_replica

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)
    GenServer.start_link(__MODULE__, init_opts, name: name)
  end

  def configure(server \\ @default_name, authority, engine_version \\ EngineVersion.version()) do
    GenServer.call(server, {:configure, authority, engine_version})
  end

  def apply_message(
        server \\ @default_name,
        message,
        now_ms \\ System.monotonic_time(:millisecond)
      ) do
    GenServer.call(server, {:apply_message, message, now_ms})
  end

  def inventory(server \\ @default_name) do
    GenServer.call(server, :inventory)
  end

  def delta(server \\ @default_name, sync_message) do
    GenServer.call(server, {:delta, sync_message})
  end

  def available?(server \\ @default_name, manifest_id, chunk_index, now_ms) do
    GenServer.call(server, {:available?, manifest_id, chunk_index, now_ms})
  end

  def leases(server \\ @default_name, manifest_id, now_ms) do
    GenServer.call(server, {:leases, manifest_id, now_ms})
  end

  def get_manifest(server \\ @default_name, manifest_id) do
    GenServer.call(server, {:get_manifest, manifest_id})
  end

  def list_manifests(server \\ @default_name) do
    GenServer.call(server, :list_manifests)
  end

  # --- GenServer callbacks ---

  @impl true
  def init(opts) do
    state = %{
      authority: Keyword.get(opts, :authority),
      engine_version: Keyword.get(opts, :engine_version, EngineVersion.version()),
      manifests: %{}
    }

    {:ok, state}
  end

  @impl true
  def handle_call({:configure, authority, engine_version}, _from, _state) do
    state = %{
      authority: authority,
      engine_version: engine_version,
      manifests: %{}
    }

    {:reply, :ok, state}
  end

  def handle_call({:apply_message, message, now_ms}, _from, state) do
    case do_apply(state, message, now_ms) do
      {:ok, outcome, next_state} -> {:reply, {:ok, outcome}, next_state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call(:inventory, _from, state) do
    {:reply, build_inventory(state.manifests), state}
  end

  def handle_call({:delta, sync_message}, _from, state) do
    {:reply, build_delta(state.manifests, sync_message), state}
  end

  def handle_call({:available?, manifest_id, chunk_index, now_ms}, _from, state) do
    available =
      case Map.fetch(state.manifests, manifest_id) do
        {:ok, entry} ->
          not Map.has_key?(entry.results, chunk_index) and
            case Map.fetch(entry.leases, chunk_index) do
              {:ok, %{"expires_at" => expires_at}} -> expires_at <= now_ms
              :error -> true
            end

        :error ->
          false
      end

    {:reply, available, state}
  end

  def handle_call({:leases, manifest_id, now_ms}, _from, state) do
    active =
      case Map.fetch(state.manifests, manifest_id) do
        {:ok, entry} ->
          entry.leases
          |> Map.values()
          |> Enum.filter(fn %{"expires_at" => expires_at} -> expires_at > now_ms end)

        :error ->
          []
      end

    {:reply, active, state}
  end

  def handle_call({:get_manifest, manifest_id}, _from, state) do
    {:reply, Map.get(state.manifests, manifest_id), state}
  end

  def handle_call(:list_manifests, _from, state) do
    {:reply, Map.values(state.manifests), state}
  end

  # --- State transitions ---

  defp do_apply(%{authority: nil}, _message, _now_ms), do: {:error, :no_authority}

  defp do_apply(state, message, now_ms) do
    with {:ok, valid} <- Protocol.validate(message) do
      case valid["type"] do
        "manifest" -> apply_manifest(state, valid)
        "lifecycle" -> apply_lifecycle(state, valid)
        "claim" -> apply_claim(state, valid, now_ms)
        "result" -> apply_result(state, valid)
        "training" -> apply_training(state, valid)
        _ -> {:error, :invalid_message}
      end
    end
  end

  defp apply_manifest(state, manifest) do
    cond do
      manifest["engine_version"] != state.engine_version ->
        {:error, :engine_version_mismatch}

      true ->
        with :ok <- Protocol.verify_admin(manifest, state.authority) do
          id = manifest["id"]

          case Map.fetch(state.manifests, id) do
            {:ok, existing} ->
              if Protocol.same_manifest?(existing.manifest, manifest) do
                {:ok, :duplicate, state}
              else
                {:error, :manifest_conflict}
              end

            :error ->
              entry = %Entry{
                manifest: manifest,
                lifecycle: %{"status" => "active", "revision" => 0}
              }

              {:ok, :applied, put_in(state.manifests[id], entry)}
          end
        end
    end
  end

  defp apply_lifecycle(state, lifecycle) do
    id = lifecycle["manifest_id"]

    case Map.fetch(state.manifests, id) do
      :error ->
        {:ok, :ignored, state}

      {:ok, entry} ->
        with :ok <- Protocol.verify_admin(lifecycle, state.authority) do
          if lifecycle["revision"] <= entry.lifecycle["revision"] do
            {:ok, :duplicate, state}
          else
            updated = %{entry | lifecycle: lifecycle}
            {:ok, :applied, put_in(state.manifests[id], updated)}
          end
        end
    end
  end

  defp apply_claim(state, claim, now_ms) do
    id = claim["manifest_id"]

    case Map.fetch(state.manifests, id) do
      :error ->
        {:ok, :ignored, state}

      {:ok, entry} ->
        index = claim["chunk_index"]

        cond do
          index >= entry.manifest["chunk_count"] ->
            {:error, :invalid_chunk}

          entry.lifecycle["status"] != "active" or Map.has_key?(entry.results, index) ->
            {:ok, :duplicate, state}

          true ->
            expires_at = now_ms + claim["ttl_ms"]
            prior_expires_at = get_in(entry.leases, [index, "expires_at"])

            if is_integer(prior_expires_at) and expires_at <= prior_expires_at do
              {:ok, :duplicate, state}
            else
              lease = Map.put(claim, "expires_at", expires_at)
              updated = %{entry | leases: Map.put(entry.leases, index, lease)}
              {:ok, :applied, put_in(state.manifests[id], updated)}
            end
        end
    end
  end

  defp apply_result(state, result) do
    id = result["manifest_id"]

    case Map.fetch(state.manifests, id) do
      :error ->
        {:ok, :ignored, state}

      {:ok, entry} ->
        index = result["chunk_index"]

        if index >= entry.manifest["chunk_count"] do
          {:error, :invalid_chunk}
        else
          case Map.fetch(entry.results, index) do
            {:ok, prior} ->
              cond do
                prior["digest"] != result["digest"] ->
                  {:error, :digest_conflict}

                not Protocol.same_summary?(prior["summary"], result["summary"]) ->
                  {:error, :summary_conflict}

                true ->
                  {:ok, :duplicate, state}
              end

            :error ->
              updated = %{
                entry
                | results: Map.put(entry.results, index, result),
                  leases: Map.delete(entry.leases, index)
              }

              {:ok, :applied, put_in(state.manifests[id], updated)}
          end
        end
    end
  end

  defp apply_training(state, report) do
    id = report["manifest_id"]

    case Map.fetch(state.manifests, id) do
      :error ->
        {:ok, :ignored, state}

      {:ok, entry} ->
        with :ok <- Protocol.verify_admin(report, state.authority) do
          cond do
            entry.manifest["phase"] != "train" ->
              {:error, :unexpected_training_report}

            entry.training != nil ->
              if entry.training["signature"] == report["signature"] do
                {:ok, :duplicate, state}
              else
                {:error, :conflicting_training_report}
              end

            true ->
              updated = %{entry | training: report}
              {:ok, :applied, put_in(state.manifests[id], updated)}
          end
        end
    end
  end

  # --- Anti-entropy inventory & delta ---

  defp build_inventory(manifests) do
    entries =
      Map.new(manifests, fn {id, entry} ->
        completed =
          Protocol.encode_completed_bitset(
            entry.manifest["chunk_count"],
            Map.keys(entry.results)
          )

        {id,
         %{
           "status" => entry.lifecycle["status"],
           "revision" => entry.lifecycle["revision"],
           "trained" => entry.training != nil,
           "completed" => completed
         }}
      end)

    {:ok, sync} = Protocol.wire_message("sync", %{"manifests" => entries})
    sync
  end

  defp build_delta(manifests, sync_message) do
    with {:ok, %{"type" => "sync", "manifests" => remote}} <- Protocol.validate(sync_message) do
      messages =
        manifests
        |> Enum.sort_by(fn {id, _} -> id end)
        |> Enum.flat_map(fn {id, entry} ->
          known = Map.get(remote, id)
          known_rev = if known, do: known["revision"], else: 0
          known_completed = if known, do: known["completed"], else: nil
          known_trained = if known, do: known["trained"], else: false

          []
          |> maybe_append(known == nil, entry.manifest)
          |> maybe_append(entry.lifecycle["revision"] > known_rev, entry.lifecycle)
          |> Kernel.++(
            entry.results
            |> Enum.sort_by(fn {idx, _} -> idx end)
            |> Enum.reject(fn {idx, _} -> Protocol.chunk_completed?(known_completed, idx) end)
            |> Enum.map(fn {_idx, result} -> result end)
          )
          |> maybe_append(entry.training != nil and not known_trained, entry.training)
        end)

      {:ok, messages}
    else
      {:ok, _other} -> {:error, :invalid_message}
      {:error, reason} -> {:error, reason}
    end
  end

  defp maybe_append(list, true, item), do: list ++ [item]
  defp maybe_append(list, false, _item), do: list
end
