const defaultMaxMemory = { mobile: "64M", desktop: "128M" };
const defaultTimeoutsMs = { boot: 60_000, appStartup: 60_000 };
export const controlTarget = "spire_swarm_control";

function defaultLoadRuntime() {
  return import("./out/index.mjs");
}

export async function bootControlVm({
  loadRuntime = defaultLoadRuntime,
  onEvent,
  onError,
  maxMemory = defaultMaxMemory,
  timeoutsMs = defaultTimeoutsMs,
} = {}) {
  const { Popcorn, schedulers, atom, tuple } = await loadRuntime();
  let output = "";
  const record = (chunk) => {
    output = (output + chunk).slice(-4096);
  };
  const diagnostics = () => (output ? `\n${output}` : "");

  const vm = new Popcorn({
    beam: {
      maxMemory,
      emulatorArgs: schedulers({ base: 1, dirtyCpu: 1, dirtyIo: 1 }),
    },
    timeoutsMs,
    onStdout: record,
    onStderr: record,
    onEvent,
    onError: (event) => {
      record(`\n${event.kind}: ${event.data}`);
      onError?.(event);
    },
  });

  try {
    await vm.boot();
  } catch (error) {
    vm.deinit();
    throw new Error(`Booting Popcorn control VM: ${error}${diagnostics()}`, { cause: error });
  }

  let closed = false;
  return {
    atom,
    tuple,
    diagnostics,
    call: (target, request, opts) => vm.call(target, request, opts),
    tryCall: (target, request, opts) => vm.tryCall(target, request, opts),
    cast: (target, request, opts) => vm.cast(target, request, opts),
    send: (target, payload, opts) => vm.send(target, payload, opts),
    onEvent: (handler) => vm.onEvent(handler),
    controlCall: (request, opts) => vm.call(controlTarget, request, opts),
    controlTryCall: (request, opts) => vm.tryCall(controlTarget, request, opts),
    controlCast: (request, opts) => vm.cast(controlTarget, request, opts),
    deinit: () => {
      if (closed) return;
      closed = true;
      vm.deinit();
    },
  };
}
