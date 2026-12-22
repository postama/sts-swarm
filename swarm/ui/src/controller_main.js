import { createControllerAdapter } from "./controller.js";
import { createSession } from "./session.js";

const adapter = createControllerAdapter({ createSession });

Object.defineProperty(window, "spireController", {
  value: adapter,
  enumerable: true,
  configurable: false,
  writable: false,
});

if (import.meta.env.PROD && "serviceWorker" in navigator) {
  void navigator.serviceWorker.register("/control-sw.js").catch((reason) =>
    console.warn("Controller shell cache unavailable", reason));
}
