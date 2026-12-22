import { createObserverAdapter } from "./observer.js";
import { createSession } from "./session.js";

const adapter = createObserverAdapter({ createSession });

Object.defineProperty(window, "spireObserver", {
  value: adapter,
  enumerable: true,
  configurable: false,
  writable: false,
});
