const speeds = [0.5, 1, 2, 4];
export { speeds };

export class PlaybackClock {
  playing = $state(false);
  speed = $state(1);
  #timer;
  #generation = 0;

  constructor(cursor, {
    schedule = (callback, delay) => setTimeout(callback, delay),
    cancel = (timer) => clearTimeout(timer),
    hidden = () => document.hidden,
  } = {}) {
    this.cursor = cursor;
    this.schedule = schedule;
    this.cancel = cancel;
    this.hidden = hidden;
  }

  play() {
    if (this.playing || this.hidden() || !this.cursor.canStepForward) return;
    this.playing = true;
    this.#schedule();
  }

  pause() {
    this.#generation++;
    this.cancel(this.#timer);
    this.#timer = undefined;
    this.playing = false;
  }

  toggle() {
    if (this.playing) this.pause();
    else this.play();
  }

  setSpeed(speed) {
    if (!speeds.includes(speed) || this.speed === speed) return;
    const resume = this.playing;
    this.pause();
    this.speed = speed;
    if (resume) this.play();
  }

  #schedule() {
    const { step } = this.cursor;
    const duration = step.phase === "enemy" ? 1450
      : step.phase === "room" ? 1250
      : step.action?.kind === "play" ? 950 : 660;
    const generation = this.#generation;
    this.#timer = this.schedule(() => {
      if (generation !== this.#generation) return;
      if (this.hidden()) return this.pause();
      this.cursor.stepForward();
      if (this.cursor.canStepForward) this.#schedule();
      else this.pause();
    }, duration / this.speed);
  }
}
