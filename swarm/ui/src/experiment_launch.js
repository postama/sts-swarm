export function launchWorkload(rounds, runs, evaluation) {
  if (![rounds, runs, evaluation].every(Number.isSafeInteger) || rounds < 1 || runs < 1 || evaluation < 0) return;
  const training = rounds * runs;
  const heldOut = rounds * evaluation;
  return { training, heldOut, total: training + heldOut };
}

export function launchIssue({ start_seed, chunk_count, rounds, width, heads, eval_runs, eval_start_seed }) {
  const lastTraining = start_seed + (chunk_count * rounds - 1);
  if (!Number.isSafeInteger(lastTraining)) {
    return ["seed", "Lower the training start seed, runs per round, or number of rounds so every seed is in range."];
  }
  if (width % heads !== 0) return ["heads", "Heads must divide Width evenly."];
  if (eval_runs) {
    const lastEvaluation = eval_start_seed + (eval_runs - 1);
    if (!Number.isSafeInteger(lastEvaluation)) {
      return ["eval-start-seed", "Lower the evaluation start seed or run count so every seed is in range."];
    }
    if (eval_start_seed <= lastTraining && lastEvaluation >= start_seed) {
      return ["eval-start-seed", `Evaluation seeds must be outside the training range (${start_seed}–${lastTraining}).`];
    }
  }
}
