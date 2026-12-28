defmodule Mix.Tasks.SpireSwarm.DeadCode do
  use Mix.Task

  @shortdoc "Checks for orphaned modules and unused public functions"

  @compiler_exports MapSet.new([
                      {:__info__, 1},
                      {:module_info, 0},
                      {:module_info, 1},
                      {:behaviour_info, 1},
                      {:__struct__, 0},
                      {:__struct__, 1},
                      {:__mix_recompile__?, 0}
                    ])

  @allowed_unused_exports MapSet.new([
                            # Node host entrypoint
                            {SpireSwarm.NodeBridge, :loop},
                            # Popcorn GenServer client APIs
                            {SpireSwarm.BlobCoordinator, :fetch},
                            {SpireSwarm.BlobCoordinator, :part_progress},
                            {SpireSwarm.BlobCoordinator, :complete},
                            {SpireSwarm.BlobCoordinator, :peer_disconnected},
                            {SpireSwarm.BlobCoordinator, :pending_digests},
                            {SpireSwarm.Session, :configure},
                            {SpireSwarm.Session, :reset},
                            {SpireSwarm.Session, :record_message},
                            {SpireSwarm.Session, :set_authorized_series},
                            {SpireSwarm.Session, :set_paused_series},
                            {SpireSwarm.Session, :set_auto_tick},
                            {SpireSwarm.Session, :on_peer_ready},
                            {SpireSwarm.Session, :mark_model_loaded},
                            {SpireSwarm.Session, :prefetch_done},
                            {SpireSwarm.Session, :tick},
                            {SpireSwarm.Session, :state_snapshot},
                            # Test-only inspection and signing helpers
                            {SpireSwarm.Protocol, :sign_admin},
                            {SpireSwarm.Protocol, :canonical_payload},
                            {SpireSwarm.Replica, :get_manifest},
                            {SpireSwarm.Replica, :available?},
                            {SpireSwarm.Mesh, :compute_peers},
                            {SpireSwarm.Mesh, :snapshot},
                            {SpireSwarm.Scheduler, :status}
                          ])

  @impl Mix.Task
  def run(args) do
    {opts, _} = OptionParser.parse!(args, strict: [no_compile: :boolean])
    unless opts[:no_compile], do: Mix.Task.run("compile")

    graph = xref_graph()
    orphans = orphan_files(graph, default_roots(graph))
    {modules, calls} = read_beams(Mix.Project.compile_path())
    audit = audit_exports(modules, calls)

    if orphans == [] and audit.unused == [] and audit.stale_allowlist == [] do
      Mix.shell().info("No orphan modules or unused public functions found.")
    else
      Enum.each(orphans, &Mix.shell().error("orphan module: #{&1}"))

      Enum.each(audit.unused, fn {mod, fun} ->
        Mix.shell().error("unused export: #{inspect(mod)}.#{fun}")
      end)

      Enum.each(audit.stale_allowlist, fn {mod, fun, reason} ->
        Mix.shell().error("stale allowlist #{inspect(mod)}.#{fun}: #{reason}")
      end)

      Mix.raise("dead-code audit failed")
    end
  end

  def orphan_files(graph, roots) when is_map(graph) and is_list(roots) do
    reachable = visit(graph, roots, MapSet.new())

    graph
    |> Map.keys()
    |> Enum.filter(&String.starts_with?(&1, "lib/spire_swarm/"))
    |> Enum.reject(&MapSet.member?(reachable, &1))
    |> Enum.sort()
  end

  def audit_exports(modules, calls), do: audit_exports(modules, calls, @allowed_unused_exports)

  def audit_exports(modules, calls, allowlist) when is_map(modules) do
    called =
      calls
      |> Enum.reject(fn
        {caller, callee, _fun, _arity} -> caller == callee
        {caller, callee, _fun} -> caller == callee
      end)
      |> Enum.map(fn
        {_caller, callee, fun, _arity} -> {callee, fun}
        {_caller, callee, fun} -> {callee, fun}
      end)
      |> MapSet.new()

    exclusions = behaviour_callbacks(modules)
    exports = exported_functions(modules)

    unused =
      exports
      |> Enum.reject(fn {mod, fun} -> MapSet.member?(called, {mod, fun}) end)
      |> Enum.reject(&MapSet.member?(exclusions, &1))
      |> Enum.reject(&MapSet.member?(allowlist, &1))
      |> Enum.sort()

    stale_allowlist =
      allowlist
      |> Enum.flat_map(fn {mod, fun} ->
        cond do
          not Enum.any?(exports, fn {exported_mod, exported_fun} ->
            exported_mod == mod and exported_fun == fun
          end) ->
            [{mod, fun, :not_exported}]

          MapSet.member?(called, {mod, fun}) ->
            [{mod, fun, :called_in_lib}]

          true ->
            []
        end
      end)
      |> Enum.sort()

    %{unused: unused, stale_allowlist: stale_allowlist}
  end

  defp xref_graph do
    output =
      Path.join(System.tmp_dir!(), "spire-swarm-xref-#{System.unique_integer([:positive])}.json")

    try do
      Mix.Task.run("xref", ["graph", "--format", "json", "--output", output])
      output |> File.read!() |> JSON.decode!()
    after
      File.rm(output)
    end
  end

  defp default_roots(graph) do
    ["lib/spire_swarm/application.ex", "lib/spire_swarm/node_bridge.ex"] ++
      Enum.filter(Map.keys(graph), &String.starts_with?(&1, "lib/mix/tasks/"))
  end

  defp visit(_graph, [], seen), do: seen

  defp visit(graph, [path | rest], seen) do
    if MapSet.member?(seen, path) do
      visit(graph, rest, seen)
    else
      neighbours = Map.get(graph, path, %{}) |> Map.keys()
      visit(graph, rest ++ neighbours, MapSet.put(seen, path))
    end
  end

  defp read_beams(compile_path) do
    compile_path
    |> Path.join("**/*.beam")
    |> Path.wildcard()
    |> Enum.reduce(%{}, fn path, acc ->
      case :beam_lib.chunks(String.to_charlist(path), [:exports, :attributes, :abstract_code]) do
        {:ok, {mod, chunks}} ->
          exports = Keyword.fetch!(chunks, :exports)
          attrs = Keyword.get(chunks, :attributes, [])
          calls = abstract_calls(mod, Keyword.get(chunks, :abstract_code))
          Map.put(acc, mod, %{exports: exports, attributes: attrs, calls: calls})

        _ ->
          acc
      end
    end)
    |> then(fn modules ->
      calls =
        for {caller, info} <- modules,
            call <- info.calls,
            do: {caller, elem(call, 0), elem(call, 1), elem(call, 2)}

      {modules, calls}
    end)
  end

  defp abstract_calls(_mod, :no_abstract_code), do: []
  defp abstract_calls(_mod, {:raw_abstract_v1, forms}), do: collect_calls(forms, [])
  defp abstract_calls(_mod, {:raw_abstract_v1, forms, _options}), do: collect_calls(forms, [])
  defp abstract_calls(_mod, _), do: []

  defp collect_calls({:call, _, {:remote, _, {:atom, _, callee}, {:atom, _, fun}}, args}, acc),
    do: collect_calls(args, [{callee, fun, length(args)} | acc])

  defp collect_calls({:fun, _, {:function, {:atom, _, callee}, {:atom, _, fun}, arity}}, acc),
    do: [{callee, fun, arity} | acc]

  defp collect_calls(tuple, acc) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> collect_calls(acc)

  defp collect_calls(list, acc) when is_list(list), do: Enum.reduce(list, acc, &collect_calls/2)
  defp collect_calls(_, acc), do: acc

  defp exported_functions(modules) do
    for {mod, %{exports: exports}} <- modules,
        String.starts_with?(Atom.to_string(mod), "Elixir.SpireSwarm."),
        {fun, arity} <- exports,
        not MapSet.member?(@compiler_exports, {fun, arity}),
        do: {mod, fun},
        into: MapSet.new()
  end

  defp behaviour_callbacks(modules) do
    compiler =
      for {mod, _info} <- modules,
          {fun, _arity} <- MapSet.to_list(@compiler_exports),
          into: MapSet.new(),
          do: {mod, fun}

    Enum.reduce(modules, compiler, fn {mod, info}, acc ->
      behaviours =
        for {key, values} <- info.attributes,
            key in [:behaviour, :behavior],
            behaviour <- values,
            do: behaviour

      callbacks =
        Enum.flat_map(behaviours, &callbacks/1) ++
          Keyword.get(info.attributes, :optional_callbacks, [])

      acc = Enum.reduce(callbacks, acc, fn {fun, _arity}, set -> MapSet.put(set, {mod, fun}) end)

      if Enum.any?(behaviours, &(&1 in [GenServer, DynamicSupervisor])) do
        Enum.reduce([{:child_spec, 1}, {:start_link, 0}, {:start_link, 1}], acc, fn {fun, _},
                                                                                    set ->
          MapSet.put(set, {mod, fun})
        end)
      else
        acc
      end
    end)
  end

  defp callbacks(behaviour) do
    _ = Code.ensure_loaded(behaviour)

    if function_exported?(behaviour, :behaviour_info, 1),
      do: behaviour.behaviour_info(:callbacks),
      else: []
  rescue
    _ -> []
  end
end
