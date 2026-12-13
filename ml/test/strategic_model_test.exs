defmodule SpireML.StrategicModelTest do
  use ExUnit.Case, async: true

  import Nx.Defn
  alias SpireML.Strategic.Model

  test "forces padding out of policy and bounds both value components" do
    entity = %{fields: List.duplicate(0.0, 28), tokens: []}

    action = %{
      tokens: [],
      scalars: List.duplicate(0.0, 24),
      joins: [],
      deltas: [],
      affected: []
    }

    one = %{
      action_count: 1,
      data: JSON.encode!(%{entities: [entity], actors: [], actions: [action]})
    }

    two = %{
      action_count: 2,
      data: JSON.encode!(%{entities: [entity], actors: [], actions: [action, action]})
    }

    schema = Model.schema()

    {inputs, labels} =
      Model.batch(
        [
          %{prepared: one, selected: 0, behavior: 1.0, value: [0.25, 0.0]},
          %{prepared: two, selected: 1, behavior: 0.5, value: [0.5, 0.0]}
        ],
        schema
      )

    assert Nx.to_list(inputs["legal_mask"]) == [[1.0, 0.0], [1.0, 1.0]]

    assert Nx.to_list(labels) == [
             [1.0, 0.0, 1.0, 0.25, 0.0, 0.0, 0.0],
             [0.0, 1.0, 0.5, 0.5, 0.0, 0.0, 0.0]
           ]

    network = Model.build(schema, %{"width" => 8, "heads" => 2})
    {init, predict} = Axon.build(network, seed: 41)

    assert [[_legal, -1.0e9, progress, win], [_a, _b, _, _]] =
             inputs |> init.(Axon.ModelState.empty()) |> predict.(inputs) |> Nx.to_list()

    assert progress > 0 and progress < 1
    assert win > 0 and win < 1
  end

  test "constant advantages leave a finite loss with no policy gradient at uniform logits" do
    labels = Nx.tensor([[1, 0, 0.5, 0.25, 0.0, 0, 0], [0, 1, 0.5, 0.25, 0.0, 0, 0]])
    predictions = Nx.tensor([[0.0, 0.0, 0.5, 0.5], [0.0, 0.0, 0.5, 0.5]])

    assert_in_delta Nx.to_number(Model.loss(labels, predictions)),
                    (0.25 ** 2 + 0.5 ** 2) / 2 - 0.01 * :math.log(2),
                    1.0e-6

    assert [[0.0, 0.0, 0.125, 0.25], [0.0, 0.0, 0.125, 0.25]] ==
             Nx.to_list(gradient(labels, predictions))
  end

  test "relative advantage favors the higher return even when both returns miss the baseline" do
    labels = Nx.tensor([[1, 0, 0, 0.5, 0.2, 0.0, 0, 0], [0, 1, 0, 0.5, 0.3, 0.0, 0, 0]])
    predictions = Nx.tensor([[0.0, 0.0, -1.0e9, 0.5, 0.5], [0.0, 0.0, -1.0e9, 0.5, 0.5]])

    assert [
             [lower_selected, lower_other, lower_masked, lower_progress, lower_win],
             [higher_other, higher_selected, higher_masked, higher_progress, higher_win]
           ] =
             Nx.to_list(gradient(labels, predictions))

    assert lower_selected > 0 and lower_other < 0
    assert higher_selected < 0 and higher_other > 0
    assert lower_masked == 0.0 and higher_masked == 0.0
    assert_in_delta lower_progress, 0.15, 1.0e-6
    assert_in_delta higher_progress, 0.10, 1.0e-6
    assert lower_win == 0.25 and higher_win == 0.25
  end

  test "caps the negative-advantage surrogate for a vanishing behavior probability" do
    labels = Nx.tensor([[1, 0, 1.0e-8, 0.5, 0.5, -1, 1], [0, 1, 0.5, 0.5, 0.5, 1, 1]])
    predictions = Nx.tensor([[0.0, 0.0, 0.5, 0.5], [0.0, 0.0, 0.5, 0.5]])

    assert_in_delta Nx.to_number(Model.loss(labels, predictions)),
                    4.5 - 0.01 * :math.log(2),
                    1.0e-6

    assert [[0.0, 0.0, 0.0, 0.0], [0.25, -0.25, 0.0, 0.0]] ==
             Nx.to_list(gradient(labels, predictions))
  end

  test "clipping stops policy gradients past both trust region boundaries" do
    # Uniform logits give a chosen probability of 0.5 and zero entropy gradient.
    # The higher-return row has ratio 2.0 and the lower-return row has ratio 0.5.
    labels = Nx.tensor([[1, 0, 0.25, 0.30, 0.0, 0, 0], [0, 1, 1.0, 0.20, 0.0, 0, 0]])
    predictions = Nx.tensor([[0.0, 0.0, 0.5, 0.5], [0.0, 0.0, 0.5, 0.5]])

    [
      [high_selected, high_other, higher_progress, higher_win],
      [low_other, low_selected, lower_progress, lower_win]
    ] =
      Nx.to_list(gradient(labels, predictions))

    assert [high_selected, high_other, low_selected, low_other] == [0.0, 0.0, 0.0, 0.0]
    assert_in_delta higher_progress, 0.10, 1.0e-6
    assert_in_delta lower_progress, 0.15, 1.0e-6
    assert higher_win == 0.25 and lower_win == 0.25
  end

  test "undiscounted full traces recover Monte Carlo advantages across episode boundaries" do
    rows = [step(0.125, 0.0, false), step(0.25, 0.0, true), step(0.0, 1.0, true)]
    values = [[0.25, 0.5], [0.5, 0.25], [0.5, 0.5]]
    [first, terminal, next_episode] = Model.gae_targets(rows, values, 1.0, 1.0)

    assert first.value == [0.375, 0.0]
    assert first.advantage == 0.75 * (0.375 - 0.25) + 0.25 * (0.0 - 0.5)
    assert terminal.value == [0.25, 0.0]
    assert terminal.advantage == 0.75 * (0.25 - 0.5) + 0.25 * (0.0 - 0.25)
    assert next_episode.value == [0.0, 1.0]
    assert next_episode.advantage == 0.75 * (0.0 - 0.5) + 0.25 * (1.0 - 0.5)
  end

  test "shorter traces attenuate distant reward changes and discount bootstrapped values" do
    first = step(0.0, 0.0, false)
    values = [[0.125, 0.25], [0.25, 0.5], [0.5, 0.75]]
    low = [first, first, step(0.0, 0.0, true)]
    high = [first, first, step(0.5, 1.0, true)]
    full_change = 0.75 * 0.5 + 0.25
    [low_first | _] = Model.gae_targets(low, values, 0.8, 0.5)
    [high_first, _, terminal] = Model.gae_targets(high, values, 0.8, 0.5)

    assert_in_delta high_first.advantage - low_first.advantage, full_change * 0.4 ** 2, 1.0e-9
    assert_in_delta hd(high_first.value), 0.26, 1.0e-9
    assert terminal.value == [0.5, 1.0]

    [clamped, _] =
      Model.gae_targets(
        [step(0.75, 0.0, false), step(0.0, 0.0, true)],
        [[0.0, 0.0], [0.5, 0.0]],
        1.0,
        0.0
      )

    assert clamped.value == [1.0, 0.0]
    assert clamped.advantage == 0.75 * 1.25
  end

  test "undiscounted GAE carries floor progress through extra zero-reward menu steps" do
    menu = step(0.0, 0.0, false)
    clear = step(0.5, 0.0, true)
    before_menu = [0.25, 0.0]
    at_menu = [0.5, 0.0]

    [direct] = Model.gae_targets([clear], [before_menu])

    [through_menu | _] =
      Model.gae_targets([menu, menu, clear], [before_menu, at_menu, at_menu])

    assert direct.value == through_menu.value
    assert direct.advantage == through_menu.advantage

    # An unpredicted floor clear still propagates through the λ trace.
    [through_menu | _] =
      Model.gae_targets([menu, menu, clear], [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0]])

    assert_in_delta hd(through_menu.value), 0.5 * 0.95 ** 2, 1.0e-9
  end

  test "PPO uses the fixed replay advantage instead of the value residual" do
    labels = Nx.tensor([[1, 0, 0.5, 0.9, 0.0, -1, 1], [0, 1, 0.5, 0.1, 0.0, 1, 1]])
    predictions = Nx.tensor([[0.0, 0.0, 0.5, 0.5], [0.0, 0.0, 0.5, 0.5]])

    [[first_chosen, _, progress, _], [_, second_chosen, _, _]] =
      Nx.to_list(gradient(labels, predictions))

    assert first_chosen > 0 and second_chosen < 0
    assert_in_delta progress, -0.2, 1.0e-6
  end

  defp step(progress, win, done), do: %{step_progress: progress, step_win: win, done: done}

  defn(gradient(labels, predictions), do: grad(predictions, &Model.loss(labels, &1)))
end
