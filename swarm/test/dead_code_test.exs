defmodule SpireSwarm.DeadCodeTest do
  use ExUnit.Case, async: false

  alias Mix.Tasks.SpireSwarm.DeadCode

  defmodule ExportFixture do
    def used(_), do: :ok
    def used(_, _), do: :ok
    def local_only, do: :ok
    def only_self_called, do: :ok
    def called_locally, do: used(:local)
    def kept, do: :ok
    def called, do: :ok
  end

  defmodule CallbackFixture do
    use GenServer

    @impl true
    def init(state), do: {:ok, state}

    def public_unused, do: :unused
  end

  test "task audits the compiled project end to end without compiling" do
    DeadCode.run(["--no-compile"])
  end

  test "orphan traversal catches isolated modules and disconnected cycles" do
    graph = %{
      "lib/spire_swarm/application.ex" => %{"lib/spire_swarm/live.ex" => "runtime"},
      "lib/spire_swarm/node_bridge.ex" => %{},
      "lib/mix/tasks/a.ex" => %{"lib/spire_swarm/task_support.ex" => "runtime"},
      "lib/spire_swarm/live.ex" => %{},
      "lib/spire_swarm/task_support.ex" => %{},
      "lib/spire_swarm/orphan.ex" => %{},
      "lib/spire_swarm/cycle_a.ex" => %{"lib/spire_swarm/cycle_b.ex" => "runtime"},
      "lib/spire_swarm/cycle_b.ex" => %{"lib/spire_swarm/cycle_a.ex" => "runtime"}
    }

    roots = [
      "lib/spire_swarm/application.ex",
      "lib/spire_swarm/node_bridge.ex",
      "lib/mix/tasks/a.ex"
    ]

    assert DeadCode.orphan_files(graph, roots) == [
             "lib/spire_swarm/cycle_a.ex",
             "lib/spire_swarm/cycle_b.ex",
             "lib/spire_swarm/orphan.ex"
           ]
  end

  test "exports count as used only when another module calls any arity" do
    modules = %{
      ExportFixture => %{
        exports: [
          {:used, 1},
          {:used, 2},
          {:local_only, 0},
          {:only_self_called, 0},
          {:called_locally, 0},
          {:kept, 0},
          {:called, 0}
        ],
        attributes: []
      }
    }

    calls = [
      {SpireSwarm.DeadCodeTest, ExportFixture, :used},
      {ExportFixture, ExportFixture, :used},
      {ExportFixture, ExportFixture, :only_self_called},
      {SpireSwarm.Other, ExportFixture, :called}
    ]

    audit =
      DeadCode.audit_exports(
        modules,
        calls,
        MapSet.new([{ExportFixture, :kept}, {ExportFixture, :called}])
      )

    assert audit.unused == [
             {ExportFixture, :called_locally},
             {ExportFixture, :local_only},
             {ExportFixture, :only_self_called}
           ]

    assert audit.stale_allowlist == [{ExportFixture, :called, :called_in_lib}]
  end

  test "behaviour callbacks and supervisor entrypoints are excluded automatically" do
    fixture = CallbackFixture

    modules = %{
      fixture => %{
        exports: fixture.__info__(:functions),
        attributes: fixture.__info__(:attributes)
      }
    }

    audit = DeadCode.audit_exports(modules, [], MapSet.new())

    assert audit.unused == [{fixture, :public_unused}]
    refute Enum.any?(audit.unused, fn {_mod, fun} -> fun in [:init, :start_link, :child_spec] end)
  end

  test "allowlist entries fail when removed or called by another library module" do
    modules = %{
      ExportFixture => %{exports: [{:kept, 0}, {:called, 0}], attributes: []}
    }

    allowed =
      MapSet.new([{ExportFixture, :kept}, {ExportFixture, :called}, {ExportFixture, :removed}])

    audit =
      DeadCode.audit_exports(modules, [{SpireSwarm.Other, ExportFixture, :called}], allowed)

    assert audit.unused == []

    assert audit.stale_allowlist == [
             {ExportFixture, :called, :called_in_lib},
             {ExportFixture, :removed, :not_exported}
           ]
  end
end
