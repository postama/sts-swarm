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

## Strategic v4

The [v4 manifest](strategic.v4.json) ran at revision `cd2bff54` in 685.05 s.
It used five rounds of 16 Ironclad campaigns on the bundled boards and four
Tactical simulations per decision for training and evaluation. Strategic began
from uniform choices and used only the current round for PPO updates. Tactical
resumed its initial checkpoint and replayed up to three rounds. All 80 training
campaigns ended in losses.

| Round | Seeds | Mean floors | Combat wins | Mean combat deck size | Cards claimed / offered | Rests / smiths | Elites entered | Strategic / Tactical decisions collected | Strategic / Tactical replay decisions |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1–16 | 6.875 | 47/63 | 11.92 | 50/66 | 0 / 7 | 12 | 274 / 1,508 | 274 / 1,508 |
| 2 | 31–46 | 8.125 | 53/69 | 11.83 | 50/71 | 2 / 17 | 11 | 315 / 1,855 | 315 / 3,363 |
| 3 | 61–76 | 5.250 | 38/54 | 11.19 | 40/57 | 0 / 4 | 11 | 235 / 1,323 | 235 / 4,686 |
| 4 | 121–136 | 7.875 | 50/66 | 11.94 | 51/70 | 1 / 15 | 13 | 316 / 1,600 | 316 / 4,778 |
| 5 | 151–166 | 6.313 | 42/58 | 11.62 | 37/63 | 0 / 5 | 7 | 266 / 1,436 | 266 / 4,359 |

The three paired policies shared evaluation seeds 101–108 and the final
Tactical checkpoint. Mean terminal HP includes combat losses. Heuristic
seed 102 hit the combat decision limit after clearing 12 floors. All other
campaigns ended in losses. Preview fallbacks and item handoffs were zero.

| Policy | Mean floors | Act I / II / III boss clears | Combat wins | Mean terminal HP | Mean combat deck size | Cards claimed / offered | Rests / smiths |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Random | 6.625 | 0 / 0 / 0 | 23/31 | 5.74 | 11.87 | 20/31 | 1 / 5 |
| Heuristic | 11.125 | 1 / 0 / 0 | 36/43 | 7.44 | 13.63 | 43/45 | 8 / 7 |
| Trained | 7.625 | 0 / 0 / 0 | 30/38 | 6.63 | 10.29 | 0/38 | 0 / 4 |

| Policy | 101 | 102 | 103 | 104 | 105 | 106 | 107 | 108 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Random | 12 | 12 | 3 | 9 | 4 | 2 | 4 | 7 |
| Heuristic | 12 | 12 | 4 | 12 | 10 | 12 | 22 | 5 |
| Trained | 4 | 9 | 4 | 7 | 5 | 10 | 12 | 10 |

### Seed 102 Gambler’s Brew fix

Commit `ee3e7a9c` made Strategic self-play commit known event die faces as part
of the selection. Rerolls still return control to the policy after revealing
their result. The v3 Trained seed-102 replay with the fix selected face 6 once
at the Lab event, finished the event, and cleared eight floors before losing.
The v4 Trained run on that seed cleared nine floors before losing.

### Dual-checkpoint resume smoke check

The 40.26 s smoke run resumed both final v4 checkpoints on training seeds 1 and
31, with one Tactical simulation per decision and one epoch per model per
round. It collected 30 / 136 and 26 / 124 Strategic / Tactical decisions.
Round 2 used 26 Strategic decisions and 260 Tactical replay decisions. The
saved checkpoints preserved parameter and vocabulary continuity, and the
first resumed Adam counters advanced from 184 to 185 for Strategic and from
3,816 to 3,821 for Tactical. On evaluation seed 101, Random, Heuristic, and
Trained cleared 10, 12, and 4 floors respectively.

### Strategic v4 artifact IDs

| Run | Artifact | SHA-256 |
| --- | --- | --- |
| v4 | Initial Tactical checkpoint | `7a7a9f1d3bb6d5821f3a31d4ca120badb21764050c856b35800e1c1dadcba669` |
| v4 | Experiment | `25af9e7db23a970470c43ab699f1332235dbec164e9fce3bbd5ebbbb9d71d2fa` |
| v4 | Paired evaluation | `5e4777be3f95652f6687ed0644fe45f002ddda88ed64ff2202758cd7b76b2945` |
| v4 | Round 1 trajectories | `af6436714432cb016a949f833b77a0662e4480a1c75aa177f496efd8cfa2b3d5` |
| v4 | Round 1 Strategic checkpoint | `2f91a3fa604fd2cbdd0fb044b3ca3d828286571056799693035678aca5eac466` |
| v4 | Round 1 Tactical checkpoint | `27250172bd8aa8aeb722d185ff5355208273eacd2fde3e92d311b64fbc66621d` |
| v4 | Round 2 trajectories | `c0b2da46a9a9695f6427ee0a7c5205f4cefcec1ccd5a6cb86a686197418233f9` |
| v4 | Round 2 Strategic checkpoint | `0c0a291e298028983e1a45d499569f07cb9bdec7cc7e5b384eca08d08c741511` |
| v4 | Round 2 Tactical checkpoint | `c1b3cda9c5ab8de6904cda8fb1aa04fc50b56902202c62b8d221ba831b7923ae` |
| v4 | Round 3 trajectories | `a57768fa221a9c7a51cb317afefc4fff9d18c833310ecae7b995d34673a4bd98` |
| v4 | Round 3 Strategic checkpoint | `289ac4ceaa877411c4a11978fe5605be81b8dbab97c052024da243181990d22e` |
| v4 | Round 3 Tactical checkpoint | `616d3ff4819f5a37664c76d808e8d92602275cab7bfd9639cf3d68470d5fcd3b` |
| v4 | Round 4 trajectories | `856635b2d7fa7d8642f92068e6411cb3ec5966f7581bc287d1000141893d33b5` |
| v4 | Round 4 Strategic checkpoint | `f1329288bbb241e0ada464c3d6a675a2a9d6bada984ddc9ce853f18344c3b292` |
| v4 | Round 4 Tactical checkpoint | `772527a9f940c215c4b1613e7860c7b6906e4393f2d5b10c1f53e2eeeb3f2806` |
| v4 | Round 5 trajectories | `1d04dacc80cd16d65f91d6f735e90cde4685b37e5b1f06c84ecd2ea9b928047a` |
| v4 | Round 5 Strategic checkpoint | `b01d4581124c10f5c338c0c720585520b73ba691b0cdace26cc308f86712e4a5` |
| v4 | Round 5 Tactical checkpoint | `66cc8ac65151c565b051e925dc9e867ffca8d1868cab55dbf28dfff183a1c63b` |
| Resume smoke | Experiment | `e2ca6bdebe687e5615ca0f9f5462c998d3df2bdd1add4ae2a826968f3adcf645` |
| Resume smoke | Paired evaluation | `596a326e655a8c341a4829563e7de2effa836b33e4c586c14135665ca173b8e0` |
| Resume smoke | Round 1 trajectories | `f08835bbd23aeb910fb3803c30a8eb079c670923cc7b2f90baf3722fd4a7f966` |
| Resume smoke | Round 1 Strategic checkpoint | `572c483bc6487900175ebf4f25e1b6e0baffdbe4434299c4afe9c636c0d4e74a` |
| Resume smoke | Round 1 Tactical checkpoint | `5166078b8ba734ef5795b02cccc9ed6548d12868ca3291f006c0426f9b25dedb` |
| Resume smoke | Round 2 trajectories | `617cf32b20e0aa63a7f3bb14fc80e524c2285e51b5630da45c26668e56035e88` |
| Resume smoke | Round 2 Strategic checkpoint | `55406ba23dfb50ec7b693a4f3986ffb7b16cb3da7524874a9720fbe7e5dd62c8` |
| Resume smoke | Round 2 Tactical checkpoint | `72b7486e1c1542d58c8324841593e812096db728f0aeeab5ed69ae22d73c387c` |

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
