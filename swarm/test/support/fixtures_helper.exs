defmodule SpireSwarm.TestFixtures do
  def training_body(manifest_id, model_char, analytics_char, overrides) do
    Map.merge(
      %{
        "manifest_id" => manifest_id,
        "model_revision" => String.duplicate(model_char, 64),
        "analytics_revision" => String.duplicate(analytics_char, 64),
        "initial_loss" => 1,
        "examples" => 1,
        "optimizer_steps" => 1,
        "epochs" => [[1, 1], [1, 1], [1, 1]],
        "strategic_initial_loss" => 0,
        "strategic_epochs" => [],
        "strategic_examples" => 0,
        "strategic_optimizer_steps" => 0
      },
      overrides
    )
  end
end
