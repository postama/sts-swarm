defmodule SpireSwarm.VocabularyTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.SpireSwarm.Vocabulary
  alias Spire.{Combat, Run, RunItems, RunRewards}
  alias Spire.Content.BoardGame.{Cards, Encounters}
  alias SpireML.Strategic.Runner
  alias SpireML.Tactical.Position
  alias SpireSwarm.{CampaignSelfPlay, Rollout, Tactical, Tensor}

  setup_all do
    {json, 0} =
      System.cmd("node", [
        "--input-type=module",
        "-e",
        """
        import { tacticalSchema } from './web/tactical_schema.mjs';
        import { strategicSchema } from './web/strategic_schema.mjs';
        console.log(JSON.stringify({ tactical: tacticalSchema, strategic: strategicSchema }));
        """
      ])

    schemas =
      Map.new(JSON.decode!(json), fn {model, schema} ->
        assert Enum.sort(Map.values(schema["vocabulary"])) ==
                 Enum.to_list(2..(schema["vocab_size"] - 1))

        {model, Tensor.schema!(schema)}
      end)

    %{schemas: schemas}
  end

  test "an upgraded draft reward from a later-act elite packs without an unknown tag", ctx do
    {run, _} = Rollout.campaign_case(201, 13)
    run = Run.step(run, {:item, :skip_run_reward})
    {items, rewards} = RunRewards.encounter(run.items, :elite, :city)
    run = %{run | items: items, rewards: rewards}

    for run <- [run, Run.step(run, {:reveal_reward, :upgraded_normal})] do
      categories =
        run
        |> Runner.frame()
        |> CampaignSelfPlay.prepare()
        |> assert_known(ctx.schemas["strategic"])

      assert "enum/upgraded_normal" in categories
    end
  end

  test "both schemas include the playable catalog and Ascension 0–13 encounter mechanics", ctx do
    categories = Vocabulary.catalog_categories()

    for {model, schema} <- ctx.schemas do
      assert MapSet.difference(categories, MapSet.new(Map.keys(schema.vocabulary))) ==
               MapSet.new(),
             model
    end
  end

  test "all-character starter and drafted frames pack without unknown mechanic tags", ctx do
    cases = [
      {200, "BGUppercut", "BGWhirlwind", "node/x_cost"},
      {201, "BGCloakAndDagger", "BGDeadlyPoison", "node/apply_poison"},
      {202, "BGAllForOne", "BGChaos", "node/channel_orb"},
      {203, "BGEstablishment", "BGCutThroughFate", "node/scry"}
    ]

    for {seed, base, upgrade, draft_category} <- cases do
      {run, rng} = Rollout.campaign_case(seed, 13, "all")
      {encounter, _, _} = Encounters.prepare("BoardGame:Jaw Worm (Easy)", 13, %{}, rng)

      assert_known(Runner.frame(run) |> CampaignSelfPlay.prepare(), ctx.schemas["strategic"])
      run = Run.step(run, {:item, :skip_run_reward})
      assert_known(tactical_frame(run.items, encounter), ctx.schemas["tactical"])

      items =
        run.items
        |> RunItems.obtain_card(Cards.fetch!(base))
        |> RunItems.obtain_card(Cards.fetch!(upgrade), upgraded: true)

      for {frame, model} <- [
            {Runner.frame(%{run | items: items}) |> CampaignSelfPlay.prepare(), "strategic"},
            {tactical_frame(%{items | deck: Enum.take(items.deck, -2)}, encounter), "tactical"}
          ] do
        categories = assert_known(frame, ctx.schemas[model])

        assert draft_category in categories,
               "#{run.character} #{model} frame lacks #{draft_category}"
      end
    end
  end

  defp tactical_frame(items, encounter) do
    {_, combat} = RunItems.begin_encounter(items, encounter)
    {combat, _} = Combat.start(combat)
    combat |> Position.frame() |> Tactical.prepare()
  end

  defp assert_known(frame, schema) do
    categories = Vocabulary.union_categories(frame, MapSet.new())
    missing = MapSet.difference(categories, MapSet.new(Map.keys(schema.vocabulary)))
    assert Enum.empty?(missing), "Unknown mechanic categories: #{inspect(Enum.sort(missing))}"

    assert <<"STI2", _::binary-size(16), count::little-32, _::little-32,
             tags::binary-size(count * 12), _::binary>> = Tensor.pack([frame], schema)

    assert count > 0
    assert Enum.all?(for(<<tag::little-32 <- tags>>, do: tag), &(&1 > 1))
    categories
  end
end
