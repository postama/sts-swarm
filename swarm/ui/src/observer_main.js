import { createObserverAdapter } from "./observer.js";
import { createSession } from "./session.js";

const adapter = createObserverAdapter({ createSession });

Object.defineProperty(window, "spireObserver", {
  value: adapter,
  enumerable: true,
  configurable: false,
  writable: false,
});

if (import.meta.env.PROD && "serviceWorker" in navigator) {
  void navigator.serviceWorker.register("/control-sw.js").catch((reason) =>
    console.warn("Observer shell cache unavailable", reason));
}
