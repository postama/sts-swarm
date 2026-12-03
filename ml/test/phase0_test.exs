defmodule SpireML.Phase0Test do
  use ExUnit.Case, async: true

  alias Spire.{Action, ModelObservation, RNG, State, Zones}
  alias SpireML.{Artifact, Dataset, Encoder, Manifest, Model, Rollout, Scenario}

  setup_all do
    spec = Manifest.load!("experiments/phase0.v1.json")
    recipe = spec["dataset"]["splits"]["train"]["recipe"]
    %{spec: spec, recipe: recipe}
  end

  test "the same seed interval replays independently in different chunks", %{spec: spec} do
    dataset = spec["dataset"]

    assert Dataset.rows(dataset, "train", 1..4) ==
             Dataset.rows(dataset, "train", 1..2) ++ Dataset.rows(dataset, "train", 3..4)

    assert_raise ArgumentError, fn -> Dataset.rows(dataset, "train", 9999..9999) end
    {run, _} = Scenario.build(spec["run"], 42)
    assert %Spire.Run{} = run
    assert {^run, _} = Scenario.build(spec["run"], 42)
    assert Rollout.finish(spec["run"], 42, 3) == {:truncated, 3}
  end

  test "encoding is identical after catalog and copy renaming and hand permutation", %{
    recipe: recipe
  } do
    recipe = %{recipe | "cards" => ["BGStrike_R"], "fixtures" => [], "copies" => 2}
    base = Scenario.prepare(recipe)
    [card] = base.cards
    [relic] = base.relics
    maps = Map.new(base.monsters, fn {key, enemy} -> {key, %{enemy | key: "original"}} end)
    base = %{base | monsters: maps}
    {first, _} = Scenario.build(base, 13)
    maps = Map.new(base.monsters, fn {key, enemy} -> {key, %{enemy | key: "renamed"}} end)

    {second, _} =
      base
      |> Map.merge(%{
        cards: [%{card | key: "other-card"}],
        relics: [%{relic | key: "other-relic"}],
        monsters: maps
      })
      |> Scenario.build(13)

    copies = second.catalog.copies |> Map.keys() |> Enum.sort()
    other_names = Enum.map(copies, &("renamed/" <> &1))
    mapping = Map.new(Enum.zip(copies, other_names))

    catalog = %{
      second.catalog
      | copies: Map.new(second.catalog.copies, fn {id, key} -> {mapping[id], key} end)
    }

    state =
      State.put_zones(second.state, second.player, Zones.new(hand: Enum.reverse(other_names)))

    second = %{second | state: state, catalog: catalog}
    reference = {:play, Action.play_card(hd(copies), hd(first.enemy_order))}
    renamed = {:play, Action.play_card(hd(other_names), hd(second.enemy_order))}
    left = Encoder.prepare(ModelObservation.observe(first), reference)
    right = Encoder.prepare(ModelObservation.observe(second), renamed)
    assert left == right
  end

  test "RNG and concealed draw order leave tensors unchanged", %{recipe: recipe} do
    recipe = %{recipe | "cards" => ["BGStrike_R", "BGDefend_R"], "fixtures" => [], "copies" => 2}
    {combat, _} = Scenario.build(recipe, 19)
    player = combat.player
    [first, second, third, fourth] = combat.catalog.copies |> Map.keys() |> Enum.sort()

    left =
      State.put_zones(
        combat.state,
        player,
        Zones.new(hand: [first, third], draw: [second, fourth])
      )

    right =
      State.put_zones(
        %{combat.state | rng: RNG.new(1_234_567)},
        player,
        Zones.new(hand: [third, first], draw: [fourth, second])
      )

    ref = {:play, Action.play_card(first, hd(combat.enemy_order))}
    one = ModelObservation.observe(%{combat | state: left})
    two = ModelObservation.observe(%{combat | state: right})
    schema = Encoder.schema([%{observation: one, action: ref}])

    assert Encoder.batch([Encoder.prepare(one, ref)], schema) ==
             Encoder.batch([Encoder.prepare(two, ref)], schema)
  end

  test "effect order and held-out numeric changes remain visible", %{recipe: recipe} do
    recipe = %{recipe | "cards" => [], "fixtures" => ["hit_expose"]}
    {one, _} = Scenario.build(recipe, 1)
    {two, _} = Scenario.build(%{recipe | "fixtures" => ["expose_hit"]}, 1)
    {three, _} = Scenario.build(%{recipe | "amounts" => [8, 8]}, 1)

    inputs =
      for combat <- [one, two, three] do
        obs = ModelObservation.observe(combat)
        ref = Enum.find(obs.legal_actions.items, &match?({:play, _}, &1))
        %{observation: obs, action: ref}
      end

    schema = Encoder.schema(inputs)

    [left, reversed, larger] =
      Enum.map(inputs, &Encoder.batch([Encoder.prepare(&1.observation, &1.action)], schema))

    refute left["tokens"] == reversed["tokens"]
    refute left["token_numbers"] == reversed["token_numbers"]
    assert left["tokens"] == larger["tokens"]
    refute left["token_numbers"] == larger["token_numbers"]
  end

  test "both architectures learn through one update and checkpoints reload exactly", %{
    recipe: recipe,
    spec: spec
  } do
    {examples, _} = Rollout.samples(recipe, 6, 2)
    schema = Encoder.schema(examples)
    [batch] = SpireML.Experiment.batches(examples, schema, 16)
    {inputs, targets} = batch

    for kind <- [:pooled, :attention] do
      model = Model.build(kind, schema, spec["model"])

      {init, update} =
        Axon.Loop.train_step(model, &Model.loss/2, Polaris.Optimizers.adam(), seed: 41)

      state = Nx.Defn.jit(init).(batch, Axon.ModelState.empty())
      updated = Nx.Defn.jit(update).(batch, state)
      {_, predict} = Axon.build(model)
      initial = predict.(state.model_state, inputs)
      learned = predict.(updated.model_state, inputs)
      refute Nx.to_binary(initial) == Nx.to_binary(learned)
      assert is_number(Nx.to_number(Model.loss(targets, learned)))
      loaded = updated.model_state |> Nx.serialize() |> Nx.deserialize()
      assert Nx.to_binary(predict.(loaded, inputs)) == Nx.to_binary(learned)
      assert Nx.deserialize(Nx.serialize(updated.optimizer_state)) == updated.optimizer_state
    end
  end

  test "artifact publication is idempotent and verifies contents" do
    root = Path.join(System.tmp_dir!(), "spire-ml-test-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(root) end)
    payload = %{seed: 1}
    assert id = Artifact.write(root, :test, payload)
    assert ^id = Artifact.write(root, :test, payload)
    assert ^payload = Artifact.read(root, :test, id)
    File.write!(Path.join([root, "test", id <> ".etf"]), "corrupt")
    assert_raise MatchError, fn -> Artifact.read(root, :test, id) end
  end
end
