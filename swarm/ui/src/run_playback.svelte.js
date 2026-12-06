// A step is a recorded combat action, a decision on a noncombat floor,
// or the floor/turn itself if it has no recorded actions.
export class RunPlayback {
  #floors = $state.raw([]);
  #position = $state.raw([-1, -1, -1]);

  get floors() { return this.#floors; }
  get activeFloorIndex() { return this.#position[0]; }
  get activeTurnIndex() { return this.#position[1]; }
  get activeActionIndex() { return this.#position[2]; }
  get activeFloor() { return this.floors[this.activeFloorIndex]; }
  get activeTurn() { return this.activeFloor?.combat?.turns[this.activeTurnIndex]; }
  get activeAction() { return this.#actions(this.activeFloor, this.activeTurnIndex)[this.activeActionIndex]; }

  #actions(floor, turn) {
    return (floor?.combat ? floor.combat.turns[turn]?.actions : floor?.decisions) ?? [];
  }

  #edge(floorIndex, last = false) {
    const floor = this.floors[floorIndex];
    const turns = floor.combat?.turns.length ?? 0;
    const turn = turns ? (last ? turns - 1 : 0) : -1;
    const actions = this.#actions(floor, turn).length;
    return [floorIndex, turn, actions ? (last ? actions - 1 : 0) : -1];
  }

  #adjacent(direction) {
    const [floor, turn, action] = this.#position;
    const active = this.activeFloor;
    const nextAction = action + direction;
    if (action >= 0 && nextAction >= 0 && nextAction < this.#actions(active, turn).length) {
      return [floor, turn, nextAction];
    }
    const nextTurn = turn + direction;
    if (turn >= 0 && nextTurn >= 0 && nextTurn < active.combat.turns.length) {
      const actions = this.#actions(active, nextTurn).length;
      return [floor, nextTurn, actions ? (direction > 0 ? 0 : actions - 1) : -1];
    }
    const nextFloor = floor + direction;
    if (nextFloor >= 0 && nextFloor < this.floors.length) return this.#edge(nextFloor, direction < 0);
  }

  get canStepForward() { return this.#adjacent(1) !== undefined; }
  get canStepBack() { return this.#adjacent(-1) !== undefined; }

  stepForward() {
    this.#position = this.#adjacent(1) ?? this.#position;
  }

  stepBack() {
    this.#position = this.#adjacent(-1) ?? this.#position;
  }

  jumpToFloor(index) {
    if (Number.isInteger(index) && this.floors[index]) this.#position = this.#edge(index);
  }

  jumpToTurn(index) {
    if (!Number.isInteger(index) || !this.activeFloor?.combat?.turns[index]) return;
    this.#position = [this.activeFloorIndex, index, this.#actions(this.activeFloor, index).length ? 0 : -1];
  }

  reset() {
    this.#floors = [];
    this.#position = [-1, -1, -1];
  }

  appendFloor(floor) {
    this.#floors = [...this.floors, floor];
    if (this.activeFloorIndex === -1) this.jumpToFloor(0);
  }

  // Completed audits return the same floor prefix that was streamed.
  complete(floors) {
    this.#floors = floors;
    if (!floors.length) this.reset();
    else if (this.activeFloorIndex < 0 || this.activeFloorIndex >= floors.length) this.jumpToFloor(0);
  }
}
