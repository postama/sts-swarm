// A cursor over the recorded route, including post-combat decisions and
// aggregate enemy phases. Each floor or turn with no actions gets one step.
export class RunPlayback {
  #floors = $state.raw([]);
  #steps = $state.raw([]);
  #index = $state(-1);

  get floors() { return this.#floors; }
  get index() { return this.#index; }
  get length() { return this.#steps.length; }
  get steps() { return this.#steps; }
  get step() { return this.#steps[this.index]; }
  get activeFloorIndex() { return this.step?.floor ?? -1; }
  get activeTurnIndex() { return this.step?.turn ?? -1; }
  get activeActionIndex() { return this.step?.actionIndex ?? -1; }
  get activeFloor() { return this.floors[this.activeFloorIndex]; }
  get activeTurn() { return this.activeFloor?.combat?.turns?.[this.activeTurnIndex]; }
  get activeAction() { return this.step?.action; }
  get canStepForward() { return this.index + 1 < this.length; }
  get canStepBack() { return this.index > 0; }

  jumpToStep(index) {
    if (Number.isInteger(index) && this.#steps[index]) this.#index = index;
  }
  stepForward() { this.jumpToStep(this.index + 1); }
  stepBack() { this.jumpToStep(this.index - 1); }
  restart() { this.jumpToStep(0); }
  finish() { this.jumpToStep(this.length - 1); }

  jumpToFloor(floor) {
    this.jumpToStep(this.#steps.findIndex((step) => step.floor === floor));
  }

  jumpToEncounter(floor) {
    const combat = this.#steps.findIndex((step) => step.floor === floor && step.phase === "combat");
    if (combat >= 0) this.jumpToStep(combat);
    else this.jumpToFloor(floor);
  }

  jumpToTurn(turn) {
    this.jumpToStep(this.#steps.findIndex((step) => step.floor === this.activeFloorIndex && step.turn === turn));
  }

  jumpToAction(actionIndex) {
    if (!this.step) return;
    const { floor, turn } = this.step;
    this.jumpToStep(this.#steps.findIndex((step) =>
      step.floor === floor && step.turn === turn && step.actionIndex === actionIndex,
    ));
  }

  #adjacentTurn(direction) {
    const current = this.step;
    if (!current) return -1;
    const other = (step) => step.floor !== current.floor || step.turn !== current.turn;
    const index = direction > 0
      ? this.#steps.findIndex((step, index) => index > this.index && other(step))
      : this.#steps.findLastIndex((step, index) => index < this.index && other(step));
    if (index < 0) return -1;
    const { floor, turn } = this.#steps[index];
    return this.#steps.findLastIndex((step, before) => before < index && (step.floor !== floor || step.turn !== turn)) + 1;
  }
  get canNextTurn() { return this.#adjacentTurn(1) >= 0; }
  get canPreviousTurn() { return this.#adjacentTurn(-1) >= 0; }
  nextTurn() { this.jumpToStep(this.#adjacentTurn(1)); }
  previousTurn() { this.jumpToStep(this.#adjacentTurn(-1)); }

  complete(floors) {
    this.#floors = floors;
    this.#steps = floors.flatMap(floorSteps);
    if (!this.length) this.#index = -1;
    else if (!this.step) this.restart();
  }
}

function floorSteps(entry, floor) {
  const decisions = (entry.decisions ?? []).map((action, actionIndex) => ({ floor, action, actionIndex, phase: "room" }));
  const turns = (entry.combat?.turns ?? []).flatMap((snapshot, turn) => {
    const actions = (snapshot.actions ?? []).map((action, actionIndex) => ({ floor, turn, action, actionIndex, phase: "combat" }));
    if (!actions.length) actions.push({ floor, turn, phase: "combat" });
    if (snapshot.enemy_before != null && snapshot.enemy_after != null) actions.push({ floor, turn, phase: "enemy" });
    return actions;
  });

  if (turns.length) {
    // These decisions precede combat. Rewards and room completion follow it.
    const start = decisions.findIndex(({ action }) => action.kind === "begin_combat");
    const before = start >= 0 ? start + 1 : decisions.findIndex(({ action }) => action.kind !== "enter_room");
    const split = before < 0 ? decisions.length : before;
    return [...decisions.slice(0, split), ...turns, ...decisions.slice(split)];
  }
  return decisions.length ? decisions : [{ floor, phase: "room" }];
}
