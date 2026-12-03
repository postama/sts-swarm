# Strategic v1 smoke run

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

## Run edge cases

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

## Artifact IDs

| Artifact | SHA-256 |
| --- | --- |
| Experiment | `4cfc09b7b1338681e5ac035ffe337530d6ac1388c2a2aa17b58836b61aea0e5d` |
| Paired evaluation | `75bd5dca1b60caedd385f14234199288e072245314ebbadbf83f6ae5744edf5c` |
| Final Strategic checkpoint | `04dfeaae3f8d3e24d5dc5cad0d4e7c56fbe2cfc1247ffeceedbf07e16ad0b544` |
| Final Tactical checkpoint | `d337065db7eb6ab733e2be9947ce89d32f0d7ac255edc814357f9c71530a5466` |
