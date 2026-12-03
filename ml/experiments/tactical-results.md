# Tactical combat experiment

Two rounds of EXLA CPU self-play training improved guided MCTS from **13/32 to
20/32 Act I wins** and from **2.78 to 3.78 mean HP**. The trained policy used
directly fell from **30/32 to 24/32 wins**, and its mean HP fell from **7.53 to
6.19**. The greedy baseline led the Act I comparison with **30/32 wins** and
**7.88 mean HP**. Training left both guided MCTS tactical scores unchanged.

## Paired evaluation

Every policy played the same starting scenarios with evaluation seeds 101–108.
HP is measured on the simulator's 12-point Ironclad scale, averaging wins
and losses. No evaluation combat reached the 80-decision cap.

| Policy | First-turn lethal | Damage and Block objective | Act I wins | Act I mean HP |
| --- | ---: | ---: | ---: | ---: |
| Random legal | 2/16 | 1/16 | 14/32 (43.8%) | 2.41 |
| Greedy preview | 16/16 | 8/16 | 30/32 (93.8%) | 7.88 |
| Unguided MCTS | 12/16 | 5/16 | 9/32 (28.1%) | 1.94 |
| Initialized policy | 16/16 | 8/16 | 30/32 (93.8%) | 7.53 |
| Trained policy | 16/16 | 8/16 | 24/32 (75.0%) | 6.19 |
| Initialized policy/value MCTS | 16/16 | 8/16 | 13/32 (40.6%) | 2.78 |
| Trained policy/value MCTS | 16/16 | 8/16 | 20/32 (62.5%) | 3.78 |

- Lethal requires spending the available energy on attacks. One hand needs
  three Strikes, and the other needs Bash before Strike to exploit Vulnerable.
- The trade-off objective requires zero HP loss through the enemy turn and
  at least two damage against an attack intent or three damage against an
  idle intent. Both versions start with the same hand. Mean damage and mean
  HP lost were 3.00 and 0.50 for greedy and for all four model configurations,
  1.56 and 0.38 for unguided MCTS, and 0.63 and 0.25 for random legal play.
- The Act I suite consists of easy Jaw Worm, Cultist, two Louse, and medium
  Jaw Worm with an Ironclad starter deck and Burning Blood.

All search policies used 12 simulations per decision and a depth cap of 16
actions. Unguided leaves used uniform random rollouts and treated ongoing
combat at the cap as zero wins with current HP. Guided leaves used the model's
win and HP predictions. Evaluation time was 28.47 seconds for unguided MCTS,
58.36 seconds for initialized MCTS, and 60.17 seconds for trained MCTS on the
local arm64 host.

## Training and reproduction

Run from `ml/` with the [pinned manifest](tactical.v1.json).

```sh
MIX_ENV=accelerated mix spire.tactical
```

The 12-wide, two-head attention model used one initialization seed (41),
eight Adam epochs per round, and a learning rate of 0.003. Training continued
the optimizer state from the first round. Policy targets were root visit
fractions, and value targets were terminal win and terminal HP fraction. The
rounds used separate seed ranges and collected every completed episode.

| Round | Rollout guide | Seeds | Wins | Labeled decisions | First → last epoch loss |
| --- | --- | --- | ---: | ---: | ---: |
| 1 | Uniform priors, random rollouts | 1–3 | 17/24 | 598 | 1.1015 → 1.0009 |
| 2 | Round 1 model | 31–33 | 15/24 | 558 | 1.0040 → 0.9630 |

Local artifacts record the source digests and runtime provenance. The
pipeline source is available in commit `b9801df8`.

| Artifact | SHA-256 |
| --- | --- |
| Experiment | `8c4adab617eeaad1d535b787a949a0e0b06a258ce39e86ea392f4bd9ffdc3e4e` |
| Round 1 trajectories | `d1067dddc13e7b7d52d7b93041d93e53fe6f71f0acc1e85f5ef0e8ccd4240fab` |
| Round 1 checkpoint | `df8eb0bd06811def57e00cec5789406f20d4c44bb48cfcc18a58620f4be61bf3` |
| Round 2 trajectories | `029b4ed092f28f8a965172766b460495dd9403a200b8bcb78c7d723871694b0f` |
| Round 2 checkpoint | `837ee8d86e7f89eec74f497e8d029c21fe5874d1ad08f4e52ff7c3da4d5669a9` |
| Evaluation | `26dd707d5ba0b13aa2d917721f7c70d9ed53ff9f5b9c3c575a93ee9e8b19a1b0` |

The evaluation holds out seeds within the same four tactical templates and
four encounters used in training. The observed gains apply to this small
paired suite at one search budget and one initialization. Search uses a
public starting deck and covers solo positions where visible zones account
for draw membership, with no concealed potion deck.
