defmodule SpireML.Character do
  @moduledoc "Printed board-game starter loadouts for solo play."

  # The simulator catalog supplies the individual cards and relics. The loadouts
  # record printed character-board HP and the physical starter card counts.
  @combat_starters %{
    "ironclad" => {10, "R", 5, 4, ["BGBash"], "BoardGame:BurningBlood"},
    "silent" => {9, "G", 5, 5, ["BGNeutralize", "BGSurvivor"], "BGRing of the Snake"},
    "defect" => {9, "B", 4, 4, ["BGZap", "BGDualcast"], "BGCrackedCore"},
    "watcher" => {9, "W", 4, 4, ["BGEruption", "BGVigilance"], "BoardGame:BGMiracles"}
  }

  @doc "Returns the default solo combat recipe fields for a character."
  def combat_starter(character) do
    {hp, color, strikes, defends, unique, relic} = Map.fetch!(@combat_starters, character)

    %{
      "character" => character,
      "max_hp" => hp,
      "copies" => 1,
      "cards" =>
        List.duplicate("BGStrike_" <> color, strikes) ++
          List.duplicate("BGDefend_" <> color, defends) ++ unique,
      "relics" => [relic, "BoardGame:BGTheDieRelic"]
    }
  end
end
