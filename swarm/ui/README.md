# Swarm Browser PWA (`swarm/ui/`)

Svelte 5 + Vite + Tailwind + Chart.js app opening in **compute-free control
mode** by default (`/` or `/control.html`), joining room `main` with a
browser-local Ed25519 admin keypair without booting compute workers or the Rust
simulator.

## Views

- **Experiments:** Follow self-play, model training, and held-out evaluation
  across concurrent series. Launch with any of the four characters or train
  across all four, at Ascension `0..13`. Set round size and starting model
  directly, with search, model, evaluation, and seeds under Advanced
  configuration. Filter by Ascension, choose training or held-out results,
  and plot performance against cumulative runs or elapsed time. The experiment
  comparison and round details support Markdown and JSON exports. Use
  **Compare rounds** to review paired held-out evaluations within one series,
  then open a seed for comparative playback.
- **Instant Run Inspector:** Replay highlighted runs from the overview or
  choose any completed run in round details. The inspector reconstructs
  gameplay from recorded public action indices and plays it back on an
  illustrated route. Step through card plays, targets, enemy phases, room
  choices, and rewards manually or at 0.5× to 4× speed. Run details includes
  the final deck and relics and an optional full model audit that re-runs
  self-play with the pinned model and verifies the exact experience record.
- **Insights:** Research training behavior by Ascension, series, character, and
  round range. Follow performance and decision measures, open illustrated card
  research, and investigate which encounters or events most often end runs.
  Detailed card, relic, and run-ending records remain sortable and exportable.
  The paired evaluation tab opens a separate workspace for held-out recordings.
- **Swarm:** Follow direct connections between the observing browser and its
  WebRTC peers. Select a browser to inspect its advertised worker slots,
  observed leases, recorded chunks, and contribution to rolling throughput.
  Start, pause, or resize local compute from the same workspace. **Invite
  device** copies a signed 30-day contributor link that starts compute
  automatically when opened. The contributor view shows local slot activity,
  recorded contributions, and current work, with the same compute controls
  and low-brightness fullscreen screensaver.
- **Settings** (in the header): Match the device theme or choose light or dark,
  configure room/relay/ICE, inspect the engine version, and manage Ed25519
  key backup/import and the local experiment cache.

## Swarm Readouts

| Readout | Source and scope |
| --- | --- |
| Connected peers | Distinct browser sessions with ready mesh links from this browser. The diagram shows these direct links. The same physical machine can host multiple sessions. |
| Contributing browsers and advertised slots | The local running pool plus fresh compute advertisements from ready peers. Presence publishes nominally every two seconds and also after completed chunks. A ready control connection may advertise no compute. |
| Active leases | Unexpired assignments this browser has observed for active experiments. An assignment may outlast a disconnected worker or expire before its outcome arrives. Local slot details show the compute engine’s own booting, ready, and running states. |
| Runs/min | Completed campaign runs over the trailing 60 seconds. The wire rate is rounded to thousandths of a run per second and converted for display. A measured zero includes slots that have never finished a run. Departed or unmeasured peers leave gaps and the aggregate can have partial coverage. |
| Recorded contribution | Accepted result summaries visible to this browser, attributed by peer session ID. Local totals span the current session and its known experiments. |
| Experiment activity | Active and paused manifests, completed chunks, observed leases, and this browser’s model-training state. Remote CPU use and remaining times are unavailable. |
| Metadata | A local indicator when an incoming mesh batch is being applied. Sent manifests, sent results, and sync requests are cumulative mesh-instance counters. |
| Experience prefetch | The active and pending counts come from the OTP Session snapshot. The panel samples the existing local API every 15 seconds while Technical diagnostics is expanded. Counts cover local prefetch operations including cache checks and peer waits. Expanded diagnostics also shows active local peer retrievals by purpose. |
| Replay evidence | Known retention eligibility comes from the session’s offered digest set. A successful read confirms access at the time of retrieval. The overview never probes the blob cache or reconstructs recordings. Retrieval failures can be retried from the replay view. |

Resizing uses the existing stop/start lifecycle and preserves accepted results.
Stopping can interrupt in-flight chunks, which can be reassigned after their
leases expire. The workspace introduces no new wire messages, storage scope,
or inputs to the engine fingerprint.

For repeatable monitoring, recording diagnostics, and physical-device
verification, see [Monitoring and recording retrieval](../MONITORING.md).

## Replay Snapshots

Floor records contain the chosen route, room decisions, and before/after HP
and gold. Combat traces provide opening hands, early-turn enemy snapshots
(including applicable die-lock updates), ordered actions with explicit card
targets where present, and HP and Block across enemy phases where recorded.
The inspector labels each snapshot by its timing. The replay does not carry
per-action board state, changing hands, historical inventories, or alternate
map branches. Card type and printed cost come from the structured catalog.
Only the run summary includes the complete final deck and relics.

## Training Behavior

Completed rounds use the signed result summaries and compact
`analytics_revision` rollups. Both remain useful after individual recordings
leave the replay window. The chart names the included rounds and shows the
numerator, denominator, and loaded-round coverage. The early window gets the
extra round when the selected range has an odd number of rounds. Windows sum
counts before dividing. A missing round stays in its original window, and
the chart leaves gaps for missing or zero-denominator observations. Trends
follow one series at a time. Detailed records aggregate the loaded rounds
under the Ascension, series, and character filters.

| Measure | Definition |
| --- | --- |
| Mean floors and win rate | Floors cleared or run wins divided by runs. |
| Act II and III reach | Runs reaching the act divided by runs with complete result summaries. |
| Combat survival, exit HP, and deck size | Wins, exit HP, or starting deck size summed over completed combats and divided by completed combats. |
| Reward acceptance and skipping | Recorded card claims or skips divided by the sum of the summary's recorded claims and skips, including supported card packs. |
| Card selection and upgrades | Selections divided by individual card offers. Offers include reward and other packs and merchant stock. Upgrade totals are observed counts, also available per run. |
| Campfire decisions | Upgrades or rests divided by recorded rests plus upgrades. Other campfire actions are outside this denominator. |
| Elites | Entries per run and wins per elite entry. |
| Merchant | Purchases or removals divided by runs. |
| Relics | Recorded acquisitions excluding starting relics. |
| Run-ending encounters and events | Attributed losses divided by all losses in the loaded rollups with complete result coverage. Capped runs are outside this denominator. |

A card can contribute more than one pick per run. Its associated outcomes are
weighted by picks. Discovery uses a minimum of three offers and applies the
researcher's higher minimum when set. Selection-change discovery requires
that minimum in each window. The rollups do not retain general room visits or
attempt counts for individual encounters, so the share of losses attributed
to an encounter provides no estimate of its loss rate.

## Paired Evaluation

Comparison opens on the latest compatible completed rounds. Pick any two
eligible rounds or swap baseline and comparison. The aggregates use the same
seed and character pairs on both sides. Rate changes are in percentage points.
The distribution and seed filters use the difference in floors cleared.

Floor uncertainty reports the mean paired floor difference (comparison minus
baseline), the number of matched pairs, and a deterministic two-sided 95%
paired Student-*t* confidence interval
($\bar{\Delta} \pm t_{0.975,\,n-1} \cdot s_\Delta / \sqrt{n}$) overall and by
character. The interval assumes matched seeds are independent draws from the
held-out population and that the mean difference is approximately normal
(approximate for discrete or skewed floor counts, especially at small $n$).
No interval is reported when fewer than two matched pairs are available
($n < 2$, $\mathrm{df} < 1$); identical outcomes across $n \ge 2$ pairs yield a
zero-width interval. Capped runs are counted separately for baseline,
comparison, and affected pairs and remain included in the floor mean and
confidence interval at their recorded truncation floors (right-censored lower
bound). Both the Compare Rounds view and its JSON/Markdown exports use the same
calculation over persisted evaluation results, including both evaluation
manifests, matched seed/character rows with per-side floors and cap status, and
the interval method metadata, so the report remains available after individual
replays leave the replay window.

Comparative playback groups records by act and floor and preserves repeated
visits in order. It uses recorded room and encounter identity where available.
Within corresponding rooms, it aligns recorded turn numbers and anchors
actions on structured card, choice, and target information. Each timeline
position points back to the individual Run Inspector cursors. Different rooms
can be inspected independently and playback holds a side when its recorded
actions end. The first, previous, and next difference controls navigate
changes in recorded observations, choices, resources, and outcomes.

Use Left and Right to step through the comparison, Shift with either arrow
for turn or room boundaries, Page Up and Page Down for floors, Home to
restart, and Space to play or pause. On narrower screens, switch the detailed
scene between rounds while both outcomes stay visible. The replay only loads
the selected seed pair. Compact results remain available after detailed
experience leaves the replay window.

Select **Analyze replay differences** to reconstruct the recordings within the
current character and round scope. Analysis requests one recording at a time
through the existing serialized playback worker. It retains compact findings
and discards the traces after processing each pair. Cancel, open an individual
recording, or change the scope to stop the current pass. Retry preserves
previously analyzed seeds. Coverage distinguishes recordings outside the
window, unavailable records, and reconstruction failures.

Patterns count eligible aligned opportunities, including unchanged ones,
and report the number of distinct affected seeds. Each occurrence names the
seed, character, floor, and repeat visit where applicable. Opening it jumps
to that beat in comparative playback. Example controls step between matching
occurrences. Close playback to return to the finding and round scope.

Recorded patterns include room destinations and types, combat outcomes and
turn counts, floor entry and exit HP, net floor HP, enemy-phase HP changes,
opening hands, opening cards and unambiguous targets, campfire decisions,
and revealed card offers and responses. Net floor HP can include room
effects after combat. Card reward decisions require matching visible offers.
Combat opening decisions require matching recorded snapshots, which cover
only part of the agent's observations. Campfire patterns count the recorded
rest or upgrade decisions without asserting identical legal options. Target
comparisons require unique recorded enemy identities within the snapshots.
The recordings do not establish alternate paths, full action availability,
or causal effects after trajectories diverge.

The campaign Chrome suite generates three training rounds and held-out
evaluations with 16 matched seeds. It checks explicit analysis, cancellation,
partial coverage and retry, evidence navigation, and comparative playback.
Set `SWARM_COMPARISON_ARTIFACTS` to capture both themes at desktop, tablet,
and phone sizes. Unit tests cover weighted training windows, repeated rooms,
ambiguous or incomplete observations, and directional reversal.
