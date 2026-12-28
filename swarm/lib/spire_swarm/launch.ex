defmodule SpireSwarm.Launch do
  @moduledoc "Launch configuration and seed coverage rules owned by the control plane."

  alias SpireSwarm.Protocol

  @keys ~w(launchMode initSeed starting label character ascension rounds runsPerRound startSeed simulations learningRate width layers heads evalRuns evalStartSeed strategicReplayRounds tacticalReplayRounds)
  @max_safe 9_007_199_254_740_991

  def validate_cli_launch_config(raw) when is_map(raw) and not is_struct(raw) do
    issues =
      raw
      |> Map.keys()
      |> Enum.reject(&(&1 in @keys))
      |> Enum.sort()
      |> Enum.map(&issue(&1, "UNKNOWN_FIELD", "Unsupported launch config field '#{&1}'."))

    mode = raw["launchMode"]

    issues =
      if mode in ["fresh", "resume"],
        do: issues,
        else:
          issues ++
            [issue("launchMode", "INVALID_VALUE", "launchMode must be 'fresh' or 'resume'.")]

    fresh? = mode == "fresh"
    resume? = mode == "resume"

    issues =
      issues
      |> add_forbidden(
        raw,
        "starting",
        fresh?,
        "starting is only valid when launchMode is 'resume'."
      )
      |> add_forbidden(
        raw,
        "initSeed",
        resume?,
        "initSeed is only valid when launchMode is 'fresh'."
      )

    {init_seed, issues} = int_value(raw, "initSeed", issues, 0, @max_safe, nil, fresh?)
    {starting, issues} = starting_value(raw, issues, resume?)
    {label, issues} = label_value(raw, issues)

    {character, issues} =
      enum_value(raw, "character", issues, "all", ["all" | Protocol.campaign_characters()])

    {ascension, issues} = int_value(raw, "ascension", issues, 0, 13, 0, false)
    {rounds, issues} = int_value(raw, "rounds", issues, 1, Protocol.max_series_rounds(), 3, false)
    {runs, issues} = int_value(raw, "runsPerRound", issues, 1, Protocol.max_chunks(), 8, false)
    {seed, issues} = int_value(raw, "startSeed", issues, 0, @max_safe, 101, false)
    {simulations, issues} = int_value(raw, "simulations", issues, 1, 64, 4, false)
    {eval_runs, issues} = int_value(raw, "evalRuns", issues, 0, 256, 8, false)

    {eval_seed, issues} =
      int_value(
        raw,
        "evalStartSeed",
        issues,
        0,
        @max_safe,
        if(eval_runs == 0, do: 0, else: 1_000_000),
        false
      )

    {strategic, issues} = int_value(raw, "strategicReplayRounds", issues, 1, 1, 1, false)
    {tactical, issues} = int_value(raw, "tacticalReplayRounds", issues, 3, 3, 3, false)
    {learning_rate, issues} = float_value(raw, "learningRate", issues, 0.003)
    {width, issues} = int_value(raw, "width", issues, 8, 128, if(fresh?, do: 16), false, true)
    {layers, issues} = int_value(raw, "layers", issues, 1, 4, if(fresh?, do: 1), false)
    {heads, issues} = int_value(raw, "heads", issues, 1, 8, if(fresh?, do: 2), false)

    issues =
      if is_integer(width) and is_integer(heads) and rem(width, heads) != 0,
        do: issues ++ [issue("heads", "INVALID_VALUE", "heads must divide width evenly.")],
        else: issues

    if issues != [] do
      summary =
        if length(issues) == 1,
          do: hd(issues)["message"],
          else: "Launch config has #{length(issues)} validation errors: #{hd(issues)["message"]}"

      {:error,
       %{
         "code" => "INVALID_LAUNCH_CONFIG",
         "message" => summary,
         "details" => %{"issues" => issues}
       }}
    else
      normalized = %{
        "launchMode" => mode,
        "character" => character,
        "ascension" => ascension,
        "rounds" => rounds,
        "runsPerRound" => runs,
        "startSeed" => seed,
        "simulations" => simulations,
        "learningRate" => learning_rate,
        "evalRuns" => eval_runs,
        "evalStartSeed" => eval_seed,
        "strategicReplayRounds" => strategic,
        "tacticalReplayRounds" => tactical
      }

      normalized = maybe_put(normalized, "initSeed", if(fresh?, do: init_seed))
      normalized = maybe_put(normalized, "starting", if(resume?, do: starting))
      normalized = maybe_put(normalized, "label", label)
      normalized = maybe_put(normalized, "width", width)
      normalized = maybe_put(normalized, "layers", layers)
      normalized = maybe_put(normalized, "heads", heads)

      manifest = %{
        "launch_mode" => mode,
        "character" => character,
        "ascension" => ascension,
        "rounds" => rounds,
        "chunk_count" => runs,
        "start_seed" => seed,
        "simulations" => simulations,
        "learning_rate" => learning_rate,
        "eval_runs" => eval_runs,
        "eval_start_seed" => eval_seed,
        "strategic_replay_rounds" => strategic,
        "tactical_replay_rounds" => tactical
      }

      manifest = maybe_put(manifest, "init_seed", if(fresh?, do: init_seed))
      manifest = maybe_put(manifest, "starting", if(fresh?, do: "fresh", else: starting))

      manifest =
        maybe_put(
          manifest,
          "parent_model_revision",
          if(resume? and starting != "latest", do: starting)
        )

      manifest = maybe_put(manifest, "label", label)
      manifest = maybe_put(manifest, "width", width)
      manifest = maybe_put(manifest, "layers", layers)
      manifest = maybe_put(manifest, "heads", heads)
      {:ok, normalized, manifest}
    end
  end

  def validate_cli_launch_config(_),
    do:
      {:error,
       %{
         "code" => "INVALID_LAUNCH_CONFIG",
         "message" => "Launch config must be a JSON object.",
         "details" => %{
           "issues" => [issue("$", "INVALID_TYPE", "Launch config must be a JSON object.")]
         }
       }}

  defp issue(field, code, message), do: %{"field" => field, "code" => code, "message" => message}
  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp add_forbidden(issues, raw, key, forbidden?, message),
    do:
      if(forbidden? and Map.has_key?(raw, key),
        do: issues ++ [issue(key, "FORBIDDEN_FIELD", message)],
        else: issues
      )

  defp int_value(raw, key, issues, min, max, fallback, required, even \\ false) do
    case Map.fetch(raw, key) do
      :error when is_integer(fallback) ->
        {fallback, issues}

      :error when required ->
        {nil, issues ++ [issue(key, "REQUIRED", "#{key} is required.")]}

      :error ->
        {fallback, issues}

      {:ok, value}
      when is_integer(value) and value >= min and value <= max and
             (not even or rem(value, 2) == 0) ->
        {value, issues}

      {:ok, _} ->
        {nil,
         issues ++
           [issue(key, "INVALID_RANGE", "#{key} must be an integer between #{min} and #{max}.")]}
    end
  end

  defp enum_value(raw, key, issues, fallback, allowed) do
    value = Map.get(raw, key, fallback)

    if value in allowed,
      do: {value, issues},
      else: {fallback, issues ++ [issue(key, "INVALID_VALUE", "#{key} is invalid.")]}
  end

  defp label_value(raw, issues) do
    case raw["label"] do
      nil ->
        {nil, issues}

      value when is_binary(value) ->
        trimmed = String.trim(value)

        cond do
          String.length(trimmed) > 48 ->
            {nil,
             issues ++ [issue("label", "INVALID_RANGE", "label must be at most 48 characters.")]}

          trimmed == "" ->
            {nil, issues}

          true ->
            {trimmed, issues}
        end

      _ ->
        {nil, issues ++ [issue("label", "INVALID_TYPE", "label must be a string.")]}
    end
  end

  defp starting_value(raw, issues, required) do
    case raw["starting"] do
      nil when not required ->
        {nil, issues}

      value when is_binary(value) ->
        value = String.trim(value)

        if value == "latest" or Regex.match?(~r/\A[0-9a-f]{64}\z/, value),
          do: {value, issues},
          else:
            {nil,
             issues ++
               [
                 issue(
                   "starting",
                   "INVALID_VALUE",
                   "starting must be 'latest' or a 64-character lowercase hex checkpoint revision."
                 )
               ]}

      _ ->
        {nil,
         issues ++
           [
             issue(
               "starting",
               "REQUIRED",
               "starting must be 'latest' or a 64-character lowercase hex checkpoint revision."
             )
           ]}
    end
  end

  defp float_value(raw, key, issues, fallback) do
    case raw[key] do
      nil ->
        {fallback, issues}

      value when is_number(value) and value >= 0.00001 and value <= 0.1 ->
        {value * 1.0, issues}

      _ ->
        {fallback,
         issues ++
           [
             issue(
               key,
               "INVALID_RANGE",
               "learningRate must be a finite number between 0.00001 and 0.1."
             )
           ]}
    end
  end
end
