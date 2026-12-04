for module <- ~w(tensor tactical) do
  Code.require_file("../lib/spire_swarm/#{module}.ex", __DIR__)
end

defmodule SpireModelNativeBench do
  alias SpireML.{Artifact, PolicyValue, Trainer}
  alias SpireML.Tactical.Model
  alias SpireSwarm.Tactical
  alias SpireTactical.Timing

  def run(bundle, limit, output) do
    schema = read(bundle, "schema.json")
    fixtures = read(bundle, "parity_fixtures.json")
    checkpoint = Artifact.read("artifacts", :tactical_checkpoint, schema["checkpoint_sha256"])
    parameters = Nx.deserialize(checkpoint.parameters)
    config = Map.take(schema, ~w(width heads))

    {_, predict} =
      Axon.build(Model.build(checkpoint.schema, config), Trainer.compiler_options("exla"))

    forward = fn inputs -> predict.(parameters, inputs) |> Nx.to_list() end

    guide = fn frame ->
      inputs =
        Timing.measure(:encoding_ms, fn ->
          Model.inputs([Model.prepare(frame)], checkpoint.schema)
        end)

      [row] = Timing.measure(:inference_ms, fn -> forward.(inputs) end)
      Timing.add(:inference_calls, 1)
      Timing.measure(:encoding_ms, fn -> PolicyValue.decode(row, length(frame.actions)) end)
    end

    workloads = [
      {"single", [hd(fixtures["frames"])]},
      {"serial-four", fixtures["frames"]},
      {"batch", [fixtures["batch"]]}
    ]

    micro =
      for {mode, workload} <- workloads do
        calls = Enum.map(workload, &tensor_inputs/1)
        Enum.each(calls, forward)

        samples =
          for _ <- 1..20 do
            {_, times} = Timing.capture(fn -> Enum.each(calls, forward) end)
            times.wall_ms
          end

        frames = Enum.sum_by(calls, &Nx.axis_size(&1["legal_mask"], 0))
        %{mode: mode, frames: frames, median_ms: Enum.at(Enum.sort(samples), 10)}
      end

    scenarios =
      for simulations <- [0, 4, 8], fixture <- fixtures["frames"] do
        {combat, deck, rng} = Tactical.decode_case(fixture)
        options = Tactical.options(schema, simulations, limit)
        play = fn -> Tactical.run(combat, deck, rng, guide, options) end
        IO.puts("CPU EXLA #{fixture["character"]}, #{simulations} simulations")
        warm = play.()
        {result, times} = Timing.capture(play)
        ^warm = result

        Map.merge(result, %{
          character: fixture["character"],
          encounter: fixture["encounter"],
          simulations: simulations,
          timings: times
        })
      end

    result = %{
      provider: "CPU EXLA",
      elixir: System.version(),
      otp: System.otp_release(),
      exla: to_string(Application.spec(:exla, :vsn)),
      micro: micro,
      scenarios: scenarios
    }

    File.write!(output, JSON.encode!(result))
  end

  defp tensor_inputs(fixture) do
    Map.new(fixture["inputs"], fn {name, array} ->
      type = if SpireTactical.Features.index_input?(name), do: :s32, else: :f32
      {name, Nx.tensor(array, type: type)}
    end)
  end

  defp read(root, file), do: root |> Path.join(file) |> File.read!() |> JSON.decode!()
end

[bundle, limit, output] = System.argv()
SpireModelNativeBench.run(bundle, String.to_integer(limit), output)
