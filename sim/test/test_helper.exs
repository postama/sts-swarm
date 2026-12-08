ExUnit.start()
Code.require_file("support/observed_consequence_helper.exs", __DIR__)
Code.require_file("support/catalog_fixture_helper.exs", __DIR__)
Code.require_file("support/hp_cost_fixture_helper.exs", __DIR__)
Code.require_file("support/hand_attack_fixture_helper.exs", __DIR__)
Code.require_file("support/row_card_fixture_helper.exs", __DIR__)
Code.require_file("support/row_power_fixture_helper.exs", __DIR__)
Code.require_file("support/card_option_fixture_helper.exs", __DIR__)
Code.require_file("support/bulk_hand_card_fixture_helper.exs", __DIR__)
Code.require_file("support/active_power_fixture_helper.exs", __DIR__)
Code.require_file("support/draw_discard_pair_fixture_helper.exs", __DIR__)
Code.require_file("support/draw_power_fixture_helper.exs", __DIR__)
Code.require_file("support/timed_card_fixture_helper.exs", __DIR__)
Code.require_file("support/draw_branch_fixture_helper.exs", __DIR__)
Code.require_file("support/scoped_card_bonus_fixture_helper.exs", __DIR__)
Code.require_file("support/optional_other_fixture_helper.exs", __DIR__)
Code.require_file("support/selected_hit_fixture_helper.exs", __DIR__)
Code.require_file("support/retention_choice_fixture_helper.exs", __DIR__)
Code.require_file("support/card_discount_fixture_helper.exs", __DIR__)

Code.require_file("support/intent_fixture_helper.exs", __DIR__)

Code.require_file("support/queued_play_fixture_helper.exs", __DIR__)

Code.require_file("support/defeat_bonus_fixture_helper.exs", __DIR__)

Code.require_file("support/card_copy_fixture_helper.exs", __DIR__)
Code.require_file("support/grant_card_fixture_helper.exs", __DIR__)
Code.require_file("support/search_play_fixture_helper.exs", __DIR__)
Code.require_file("support/attachment_fixture_helper.exs", __DIR__)

defmodule Spire.CombatTestHelper do
  @moduledoc false
  alias Spire.Combat

  def end_turn_and_resolve(combat) do
    {waiting, trace} = Combat.step(combat, :end_turn)
    resolve_end_turn(waiting, trace)
  end

  defp resolve_end_turn(%{phase: :discard} = combat, trace) do
    case Combat.legal_actions(combat) do
      [{:reaction, _} = reaction] ->
        {next, effects} = Combat.step(combat, reaction)
        resolve_end_turn(next, trace ++ effects)

      _ ->
        {combat, trace}
    end
  end

  defp resolve_end_turn(combat, trace), do: {combat, trace}
end
