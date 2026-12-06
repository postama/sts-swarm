const initialDelay = 5000;
const maxDelay = 300_000;

export function deferAdvance(run, now, message) {
  run.advanceDelay = Math.min(maxDelay, run.advanceDelay ? run.advanceDelay * 2 : initialDelay);
  run.nextAdvanceAt = now + run.advanceDelay;
  run.advanceStatus = message;
}

export function resetAdvance(run) {
  run.advanceDelay = 0;
  run.nextAdvanceAt = 0;
  run.advanceStatus = undefined;
  run.waitingForExperience = undefined;
}
