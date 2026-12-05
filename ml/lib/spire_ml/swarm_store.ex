defmodule SpireML.SwarmStore do
  @moduledoc "Reads the swarm completion index and exchanges immutable SHA-256 blobs."

  alias SpireML.Artifact

  @digest ~r/\A[0-9a-f]{64}\z/
  @model_files ~w(model.onnx schema.json parity_fixtures.json)

  def open(location) do
    case URI.parse(location) do
      %URI{scheme: scheme, host: host} = uri
      when scheme in ["http", "https"] and is_binary(host) ->
        {:ok, _} = Application.ensure_all_started(:inets)
        {:ok, _} = Application.ensure_all_started(:ssl)
        {:http, uri}

      %URI{scheme: nil} ->
        {:disk, Path.expand(location)}

      _ ->
        raise ArgumentError, "store must be a directory or HTTP(S) origin"
    end
  end

  def index({:disk, root}, room, admin, id) do
    prefix = Path.join([root, "rooms", room, "v3", admin])
    manifest = Path.join([id, "manifest"])
    chunks = Path.join([prefix, id, "chunks"])

    chunk_entries =
      case File.ls(chunks) do
        {:ok, names} ->
          for name <- names, canonical_index?(name), do: Path.join([id, "chunks", name])

        {:error, :enoent} ->
          []

        {:error, reason} ->
          raise File.Error, reason: reason, action: "list", path: chunks
      end

    Map.new([manifest | chunk_entries], &{&1, File.read!(Path.join(prefix, &1))})
  end

  def index({:http, base}, room, admin, _id) do
    base
    |> request(:get, "/rooms/#{room}/index", %{"admin" => admin})
    |> JSON.decode!()
  end

  defp canonical_index?(name), do: Regex.match?(~r/\A(?:0|[1-9][0-9]{0,3})\z/, name)

  def read(store, hash) do
    unless is_binary(hash) and Regex.match?(@digest, hash),
      do: raise(ArgumentError, "invalid swarm blob SHA-256")

    bytes =
      case store do
        {:disk, root} -> File.read!(Path.join([root, "blobs", hash]))
        {:http, base} -> request(base, :get, "/blobs/#{hash}")
      end

    unless Artifact.digest(bytes) == hash, do: raise(ArgumentError, "swarm blob SHA-256 mismatch")
    bytes
  end

  def publish_model(store, bundle) do
    names =
      if File.exists?(Path.join(bundle.path, "weights.bin")),
        do: @model_files ++ ["weights.bin"],
        else: @model_files

    files = Enum.map(names, &{&1, File.read!(Path.join(bundle.path, &1))})

    descriptor =
      Enum.map_join(files, fn {name, bytes} -> "#{name} #{Artifact.digest(bytes)}\n" end)

    unless Artifact.digest(descriptor) == bundle.sha256,
      do: raise(ArgumentError, "model bundle SHA-256 mismatch")

    Enum.each(files, fn {_name, bytes} -> put(store, bytes) end)
    put(store, descriptor)
  end

  def model_schema(store, revision) do
    case String.split(read(store, revision), "\n") do
      ["model.onnx " <> model, "schema.json " <> schema, "parity_fixtures.json " <> parity | rest] ->
        weights =
          case rest do
            [""] -> []
            ["weights.bin " <> hash, ""] -> [hash]
            _ -> raise ArgumentError, "invalid model descriptor"
          end

        unless Enum.all?([model, schema, parity | weights], &Regex.match?(@digest, &1)),
          do: raise(ArgumentError, "invalid model descriptor")

        store |> read(schema) |> JSON.decode!()

      _ ->
        raise ArgumentError, "invalid model descriptor"
    end
  end

  def put(store, bytes) do
    hash = Artifact.digest(bytes)

    case store do
      {:http, base} -> request(base, :put, "/blobs/#{hash}", nil, bytes)
      {:disk, root} -> publish_file(root, hash, bytes)
    end

    hash
  end

  defp publish_file(root, hash, bytes) do
    directory = Path.join(root, "blobs")
    File.mkdir_p!(directory)
    path = Path.join(directory, hash)
    temporary = Path.join(directory, ".tmp-#{Base.url_encode64(:crypto.strong_rand_bytes(12))}")
    File.write!(temporary, bytes, [:binary, :exclusive, :sync])

    try do
      case File.ln(temporary, path) do
        :ok -> :ok
        {:error, :eexist} -> ^bytes = File.read!(path)
        {:error, reason} -> raise File.Error, reason: reason, action: "publish", path: path
      end
    after
      File.rm!(temporary)
    end
  end

  defp request(base, method, path, query \\ nil, bytes \\ nil) do
    url =
      URI.to_string(%{base | path: path, query: query && URI.encode_query(query), fragment: nil})

    ssl = [
      verify: :verify_peer,
      cacerts: :public_key.cacerts_get(),
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]

    options = [timeout: 60_000, connect_timeout: 10_000, autoredirect: false, ssl: ssl]
    request = if bytes, do: {url, [], ~c"application/octet-stream", bytes}, else: {url, []}

    case :httpc.request(method, request, options, body_format: :binary) do
      {:ok, {{_, status, _}, _, body}} when status in 200..299 -> body
      {:ok, {{_, status, _}, _, _}} -> raise "swarm store #{method} #{path}: HTTP #{status}"
      {:error, reason} -> raise "swarm store #{method} #{path}: #{inspect(reason)}"
    end
  end
end
