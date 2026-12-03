defmodule SpireML.Artifact do
  @moduledoc "Versioned local artifacts with content-addressed, atomic publication."
  @version 1

  def bytes(value), do: :erlang.term_to_binary(value, [:deterministic])
  def digest(binary), do: Base.encode16(:crypto.hash(:sha256, binary), case: :lower)
  def id(value), do: value |> bytes() |> digest()

  def write(root, kind, payload) do
    data = bytes(%{version: @version, kind: kind, payload: payload})
    hash = digest(data)
    dir = Path.join(root, Atom.to_string(kind))
    File.mkdir_p!(dir)
    path = Path.join(dir, hash <> ".etf")

    if File.exists?(path) do
      ^data = File.read!(path)
    else
      temporary = path <> ".#{System.unique_integer([:positive])}.tmp"
      File.write!(temporary, data, [:exclusive, :binary])

      try do
        case File.ln(temporary, path) do
          :ok -> :ok
          {:error, :eexist} -> ^data = File.read!(path)
          {:error, reason} -> raise File.Error, reason: reason, action: "publish", path: path
        end
      after
        File.rm!(temporary)
      end
    end

    hash
  end

  def read(root, kind, hash) do
    unless Regex.match?(~r/\A[0-9a-f]{64}\z/, hash),
      do: raise(ArgumentError, "invalid artifact digest")

    path = Path.join([root, Atom.to_string(kind), hash <> ".etf"])
    data = File.read!(path)
    ^hash = digest(data)
    %{version: @version, kind: ^kind, payload: payload} = :erlang.binary_to_term(data)
    payload
  end
end
