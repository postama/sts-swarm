defmodule Spire.OptionalOtherFixture do
  @moduledoc false
  import ExUnit.Assertions
  alias Spire.{Action, Actor, CardPlay, Catalog, Choices, Codec, State, Zones}

  def verify(definitions, name) do
    cases =
      __DIR__
      |> Path.join("../fixtures/" <> name <> ".json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for example <- cases do
      key = example["key"]

      actors =
        Map.new(0..(example["count"] - 1), fn i ->
          {"e#{i}",
           Actor.new(:enemy, example["hp"], 40,
             block: rem(i, 2),
             vulnerable: if(i == 1, do: 0, else: 1)
           )}
        end)
        |> Map.put(
          "p",
          Actor.new(:player, 10, 10,
            energy: 2,
            strength: example["strength"],
            weak: example["weak"]
          )
        )

      initial = State.new(actors, example["seed"]) |> State.put_zones("p", Zones.new(hand: [key]))
      catalog = Catalog.new(definitions, %{key => key})
      actions = CardPlay.legal_actions(initial, catalog, "p")
      assert Enum.map(actions, & &1.target) == Enum.map(0..(example["count"] - 1), &"e#{&1}")

      for result <- example["results"] do
        target = "e#{result["target"]}"
        {waiting, trace} = CardPlay.play(initial, catalog, "p", Action.play_card(key, target))

        assert CardPlay.preview(initial, catalog, "p", Action.play_card(key, target)) ==
                 Choices.result(waiting, trace)

        selected = if result["other"] == :null, do: [], else: ["e#{result["other"]}"]

        {done, trace} =
          if waiting.pending_choice do
            expected = [
              []
              | Enum.map(
                  Enum.reject(0..(example["count"] - 1), &(&1 == result["target"])),
                  &["e#{&1}"]
                )
            ]

            assert Choices.available(waiting) == expected
            assert State.actor!(waiting, target).hp == example["hp"]
            assert State.zones!(waiting, "p").playing == [key]
            assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
            {done, trace} = Choices.resolve(waiting, selected, combat: true)
            assert Choices.preview(waiting, selected, combat: true) == Choices.result(done, trace)
            {done, trace}
          else
            assert example["count"] == 1
            {waiting, []}
          end

        assert is_list(trace)
        expected = result["after"]

        for {enemy, i} <- Enum.with_index(expected["enemies"]) do
          actual = State.actor!(done, "e#{i}")

          assert {actual.hp, actual.block, actual.vulnerable} ==
                   {enemy["hp"], enemy["block"], enemy["vulnerable"]}
        end

        assert State.actor!(done, "p").weak == expected["weak"]
        assert State.actor!(done, "p").energy == expected["energy"]
        assert State.zones!(done, "p").discard == expected["discard"]
        assert State.zones!(done, "p").playing == []
        assert done.rng.state == expected["rng_state"]
        assert Codec.decode_state(Codec.encode_state(done)) == done
      end
    end

    length(cases)
  end
end
