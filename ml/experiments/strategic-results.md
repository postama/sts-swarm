# Strategic campaign experiments

## Bundled-board benchmarks

The `a5812e0b` baseline and the normalized-advantage [v1 run](strategic.v1.json)
at `cc25fe47` used two rounds of four seeds. [v2](strategic.v2.json) ran at
`f67267c6` with three rounds of eight. All three runs used 12 training and
8 evaluation simulations per combat decision. Each paired evaluation used
the same final Tactical checkpoint for all three Strategic policies.

| Run | Policy | Mean floors | Act I / II / III boss clears | Combat wins | Mean terminal HP | Mean combat deck size |
| --- | --- | ---: | --- | ---: | ---: | ---: |
| `a5812e0b` | Random | 7.25 | 0 / 0 / 0 | 12/16 | 6.81 | 10.75 |
| `a5812e0b` | Heuristic | 12.50 | 1 / 0 / 0 | 21/25 | 6.28 | 13.92 |
| `a5812e0b` | Trained | 4.50 | 0 / 0 / 0 | 7/11 | 4.82 | 9.64 |
| v1 | Random | 7.25 | 0 / 0 / 0 | 12/16 | 6.38 | 10.75 |
| v1 | Heuristic | 13.50 | 1 / 0 / 0 | 23/27 | 6.26 | 13.89 |
| v1 | Trained | 6.00 | 0 / 0 / 0 | 9/13 | 5.46 | 12.08 |
| v2 | Random | 7.125 | 0 / 0 / 0 | 24/32 | 5.97 | 10.88 |
| v2 | Heuristic | 12.625 | 2 / 0 / 0 | 42/50 | 7.32 | 14.10 |
| v2 | Trained | 6.75 | 0 / 0 / 0 | 26/34 | 6.09 | 9.94 |

Every evaluation run ended in a loss, with zero preview fallbacks and item
handoff decisions. Mean terminal HP includes losses. Wall-clock times were
161.35 s for the baseline, 174.29 s for v1, and 405.25 s for v2.

### Floors cleared by seed

| Run | Policy | 101 | 102 | 103 | 104 | 105 | 106 | 107 | 108 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `a5812e0b` | Random | 5 | 8 | 7 | 9 | — | — | — | — |
| `a5812e0b` | Heuristic | 12 | 8 | 12 | 18 | — | — | — | — |
| `a5812e0b` | Trained | 3 | 7 | 4 | 4 | — | — | — | — |
| v1 | Random | 5 | 8 | 7 | 9 | — | — | — | — |
| v1 | Heuristic | 12 | 12 | 12 | 18 | — | — | — | — |
| v1 | Trained | 9 | 7 | 4 | 4 | — | — | — | — |
| v2 | Random | 5 | 8 | 7 | 9 | 7 | 12 | 2 | 7 |
| v2 | Heuristic | 12 | 8 | 15 | 18 | 12 | 12 | 12 | 12 |
| v2 | Trained | 4 | 8 | 10 | 5 | 5 | 5 | 5 | 12 |

### Bundled-board artifact IDs

| Run | Artifact | SHA-256 |
| --- | --- | --- |
| `a5812e0b` | Experiment | `5c06f02eb8df01a94a03deaecffe3e4e8cfb8b1f5d99c84ed198dc21ea729d3c` |
| `a5812e0b` | Paired evaluation | `7f881911fc2ff981346a3e8e18164815defa89157faf192f94e30098b1538cec` |
| `a5812e0b` | Final Strategic checkpoint | `1efb3a8669b4e600229250dbdd00a71a48c86cb98968ba58d13357046fc07d39` |
| `a5812e0b` | Final Tactical checkpoint | `cc39ad415aee04080d166352738a30f4869cd0aec156fdc3b4078596937941c4` |
| v1 | Experiment | `276505d7ae35905ee3fd963f2b5bce9a86733f64f28937e94558f29cb3cdd8f6` |
| v1 | Paired evaluation | `d2283602d983d3990cec8703cdf565c142a8a79d9c56b3ee7b3021c93eeaa166` |
| v1 | Final Strategic checkpoint | `85b962d819bfa9279ae8b353bb6fc1fb2779561c49cb79ebd0d05e1c41517520` |
| v1 | Final Tactical checkpoint | `e0ea571df71f1f7aa5e58afb506201ae0c45a0209e159344a6b504a2cfd5df05` |
| v2 | Experiment | `4993e8f1ed01df4ab7a88f8e467d4b89c82a7171574676f5516be46278e6e37d` |
| v2 | Paired evaluation | `2ffe558bf301a735723dc7b9a8c07206da98c581709961a1574254003ea5cd48` |
| v2 | Final Strategic checkpoint | `7f045e42e4cffe9396a6978565b60b3e04a2e9df928e0016ec1b11454aca7695` |
| v2 | Final Tactical checkpoint | `b14a097cbaa1916f7690039ccee4717c3fa09888228a1eaa38ed8b266dc679ef` |

## Strategic v3 and v3 PPO-Clip

Both runs used the [v3 manifest](strategic.v3.json), three rounds of 16 training
seeds, and four Tactical simulations per decision during training and evaluation.
The v3 experiment ran at `77a880a9` in 463.48 s. The PPO-Clip experiment ran at
`dc3a6a6c` in 452.16 s. They started from the same Tactical checkpoint. Within
each run, all three Strategic policies used that run's final Tactical checkpoint.

| Run | Policy | Mean floors | Act I / II / III boss clears | Combat wins | Mean terminal HP | Mean combat deck size |
| --- | --- | ---: | --- | ---: | ---: | ---: |
| v3 | Random | 7.375 | 0 / 0 / 0 | 25/33 | 6.39 | 11.03 |
| v3 | Heuristic | 10.875 | 1 / 0 / 0 | 34/42 | 6.98 | 13.76 |
| v3 | Trained | 4.750 | 0 / 0 / 0 | 17/24 | 6.63 | 10.42 |
| v3 PPO-Clip | Random | 7.375 | 0 / 0 / 0 | 25/33 | 6.15 | 11.03 |
| v3 PPO-Clip | Heuristic | 10.000 | 0 / 0 / 0 | 31/39 | 7.41 | 13.46 |
| v3 PPO-Clip | Trained | 8.125 | 0 / 0 / 0 | 27/35 | 6.54 | 10.91 |

Every run ended in a loss except v3 Trained seed 102, which hit the 2,000-decision
limit after clearing four floors. Replay matched the saved outcome. At the
fifth-floor event (`r4_1`), the trained policy used Gambler’s Brew to select die
face 6 and then selected the same face 1,913 more times without changing state.
The face selection stayed legal until commitment, and the policy repeatedly
passed over the legal `:lock_event_die` action. PPO-Clip Trained reached 12
cleared floors on seed 102 before losing. Preview fallbacks and item handoffs
were zero across both paired evaluations.

| Run | Policy | 101 | 102 | 103 | 104 | 105 | 106 | 107 | 108 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| v3 | Random | 5 | 8 | 4 | 9 | 4 | 12 | 5 | 12 |
| v3 | Heuristic | 5 | 12 | 10 | 15 | 9 | 12 | 12 | 12 |
| v3 | Trained | 7 | 4 | 3 | 4 | 4 | 5 | 4 | 7 |
| v3 PPO-Clip | Random | 5 | 8 | 4 | 9 | 4 | 12 | 5 | 12 |
| v3 PPO-Clip | Heuristic | 12 | 12 | 12 | 12 | 4 | 12 | 12 | 4 |
| v3 PPO-Clip | Trained | 12 | 12 | 3 | 4 | 10 | 10 | 7 | 7 |

| Run | Artifact | SHA-256 |
| --- | --- | --- |
| Both | Initial Tactical checkpoint | `7a7a9f1d3bb6d5821f3a31d4ca120badb21764050c856b35800e1c1dadcba669` |
| v3 | Experiment | `5ee6e0f094e2ea3fb8d81aa980620607a40bc3e9584f52c37286010ffad2824c` |
| v3 | Paired evaluation | `a8f34a8ee3bb230ec857bec7f4dd3879ec85516a4c83da4cdbdd7a6f28213297` |
| v3 | Final Strategic checkpoint | `a33a13cf083cc7f13fc684aba3fa986521b94d9dcb5e97b817d5947013abb9e6` |
| v3 | Final Tactical checkpoint | `377cc25e3cb7c96c345922c974d19178c66ab460b848bd46df58a93e964bc137` |
| v3 PPO-Clip | Experiment | `ec8a34b79e60769056e1f7b2de3aba995c7049a5b3320ed68431a859e045f486` |
| v3 PPO-Clip | Paired evaluation | `cd41644d8523d411c64fd49fcef0da732cd149286930f8a503e40453e7e64ad5` |
| v3 PPO-Clip | Final Strategic checkpoint | `8acc2d21b8256ad726dd59c2f500169d57e3f55114ce1d228ad1e9e71a5be0e9` |
| v3 PPO-Clip | Final Tactical checkpoint | `a3d840ef8583939f45debc9bba4dccf4698321df087fc14229abba67312b2389` |

## Strategic v1 smoke run

Ran `mix spire.strategic --smoke` in `ml/` on December 3, 2026, at
revision `5c287ab2`. The campaign used the Ironclad starter deck, Neow,
and the v1 placeholder layouts. EXLA ran on CPU with one Tactical simulation
per decision and one training epoch per round.

| Training seed | Strategic decisions | Tactical decisions | Combat wins | Floors cleared | Mean combat deck size |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 10 | 91 | 2 / 3 | 2 | 13.00 |
| 31 | 15 | 68 | 2 / 3 | 3 | 11.33 |

The second round replayed 25 Strategic and 159 Tactical decisions across both
datasets. Both models continued their preceding parameters and Adam states.

All evaluation policies shared held-out seed 101, the final Tactical
checkpoint, and the same Tactical search settings.

| Strategic policy | Mean floors cleared | Act I / II / III boss clears | Full-run wins | Combat wins | Combat win rate | Mean terminal HP | Mean combat deck size |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| Random | 1.0 | 0 / 0 / 0 | 0 | 1 / 2 | 50% | 6.00 | 10.00 |
| Heuristic | 7.0 | 0 / 0 / 0 | 0 | 3 / 4 | 75% | 5.75 | 12.50 |
| Trained | 7.0 | 0 / 0 / 0 | 0 | 1 / 2 | 50% | 5.50 | 10.50 |

Heuristic and Trained reached the Act I boss. All smoke campaigns ended in
Act I, so this run verifies co-training and evaluation plumbing. A separate
seeded runner test uses a high-damage fixture deck to traverse all three
Acts, exercise boss rewards and Act transitions, and encode Strategic
decisions in every Act.

### Run edge cases

- The engine offers `end_run` alongside continuation after the Act I and II
  bosses. Campaign policies use continuation when available. The engine's
  floor and boss counters reset on Act transitions, so the runner accumulates
  settled floors and regional boss clears across Acts. A room where the
  player dies gives no floor credit.
- Campaign combats carry a concealed potion deck. Tactical search uses the
  public deck count and samples from the physical catalog after accounting for
  visible owned and offered copies. This approximates the hidden deck when
  its exact composition or recycle order is unavailable.
- Run-layer item handoffs use legal scripted decisions, then resume the same
  combat. When the public card list cannot account for the draw pile, such as
  when a newly inserted temporary card is still concealed, the runner uses
  a public preview heuristic for that decision. The smoke run invoked neither
  path.
- A decision cap leaves the current run unfinished. Completed combats still
  supply terminal Tactical labels, and the partial run supplies no Strategic
  labels. Tests cover this case.

### Smoke artifact IDs

| Artifact | SHA-256 |
| --- | --- |
| Experiment | `4cfc09b7b1338681e5ac035ffe337530d6ac1388c2a2aa17b58836b61aea0e5d` |
| Paired evaluation | `75bd5dca1b60caedd385f14234199288e072245314ebbadbf83f6ae5744edf5c` |
| Final Strategic checkpoint | `04dfeaae3f8d3e24d5dc5cad0d4e7c56fbe2cfc1247ffeceedbf07e16ad0b544` |
| Final Tactical checkpoint | `d337065db7eb6ab733e2be9947ce89d32f0d7ac255edc814357f9c71530a5466` |
