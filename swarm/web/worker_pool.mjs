export async function createWorker() {
  const { Popcorn, schedulers } = await import("./out/index.mjs");
  let output = "";
  const record = (chunk) => { output = (output + chunk).slice(-2048); };
  const vm = new Popcorn({
    beam: {
      // Popcorn itself creates a dedicated Web Worker for each VM.
      emulatorArgs: schedulers({ base: 1, dirtyCpu: 1, dirtyIo: 1 }),
    },
    timeoutsMs: { boot: 60_000, appStartup: 60_000 },
    onStdout: record,
    onStderr: record,
    onError: (event) => record(`\n${event.kind}: ${event.data}`),
  });
  return { vm, diagnostics: () => output ? `\n${output}` : "" };
}

export async function engineVersion(workerFactory = createWorker) {
  const { vm, diagnostics } = await workerFactory();
  try {
    await vm.boot();
    return await vm.call("spire_swarm_worker", ["engine_version"], { timeoutMs: 10_000 });
  } catch (error) {
    throw new Error(`Checking Popcorn engine version: ${error}${diagnostics()}`, { cause: error });
  } finally {
    vm.deinit();
  }
}
