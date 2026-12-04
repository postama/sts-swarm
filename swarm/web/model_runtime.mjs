export async function createTacticalModel(bytes, schema, preferred = "webgpu") {
  let ort;

  async function open(provider) {
    if (provider === "wasm" && globalThis.process?.versions?.node) {
      ort = await import("onnxruntime-web");
    } else {
      ort = provider === "webgpu"
        ? await import("/ort/ort.webgpu.min.mjs")
        : await import("/ort/ort.wasm.min.mjs");
      ort.env.wasm.wasmPaths = new URL("/ort/", import.meta.url).href;
    }
    ort.env.wasm.numThreads = 1;
    return ort.InferenceSession.create(bytes, { executionProviders: [provider] });
  }

  let provider = preferred;
  let fallback;
  let session;
  let adapter;

  async function useWasm(error) {
    fallback = String(error);
    await session?.release();
    session = await open("wasm");
    provider = "wasm";
  }

  try {
    if (provider === "webgpu") {
      const gpu = await navigator.gpu?.requestAdapter();
      if (!gpu) throw new Error("Chrome did not expose a WebGPU adapter");
      const { vendor, architecture, device, description, isFallbackAdapter } = gpu.info;
      adapter = { vendor, architecture, device, description, isFallbackAdapter };
    }
    session = await open(provider);
  } catch (error) {
    if (provider !== "webgpu") throw error;
    await useWasm(error);
  }

  return {
    get provider() { return provider; },
    get fallback() { return fallback; },
    adapter,
    close: () => session.release(),
    async predict(inputs, packed = false) {
      let inferenceMs = 0;
      let encodingMs = 0;

      async function forward() {
        const start = performance.now();
        const feeds = {};
        let outputs;

        try {
          for (const [name, spec] of Object.entries(schema.inputs)) {
            feeds[name] = packed
              ? binaryTensor(ort, inputs[name], spec)
              : arrayTensor(ort, inputs[name], spec);
          }

          const beforeRun = performance.now();
          encodingMs += beforeRun - start;
          try {
            outputs = await session.run(feeds);
          } finally {
            inferenceMs += performance.now() - beforeRun;
          }
          const beforeDecode = performance.now();
          const predictions = decode(outputs, feeds.legal_mask);
          encodingMs += performance.now() - beforeDecode;
          return { predictions, inferenceMs, encodingMs };
        } finally {
          for (const tensor of Object.values(feeds)) tensor.dispose();
          for (const tensor of Object.values(outputs ?? {})) tensor.dispose();
        }
      }

      try {
        return await forward();
      } catch (error) {
        if (provider !== "webgpu") throw error;
        await useWasm(error);
        return forward();
      }
    },
  };
}

function binaryTensor(ort, { data, shape }, { type }) {
  const raw = Uint8Array.fromBase64(data);
  const View = type === "int32" ? Int32Array : Float32Array;
  return new ort.Tensor(type, new View(raw.buffer, raw.byteOffset, raw.byteLength / 4), shape);
}

function arrayTensor(ort, array, { type }) {
  const shape = [];
  for (let dim = array; Array.isArray(dim); dim = dim[0]) shape.push(dim.length);
  return new ort.Tensor(type, array.flat(Infinity), shape);
}

function decode({ policy_logits: logits, combat_value: value }, mask) {
  const [batch, actions] = mask.dims;

  return Array.from({ length: batch }, (_, i) => {
    const offset = i * actions;
    const row = logits.data.subarray(offset, offset + actions);
    const live = Array.from(row).filter((logit, j) => {
      if (mask.data[offset + j] !== 0) return true;
      if (logit !== -1e9) throw new Error("ONNX returned an unmasked illegal action");
      return false;
    });
    const max = Math.max(...live);
    const weights = live.map((logit) => Math.exp(logit - max));
    const sum = weights.reduce((total, weight) => total + weight, 0);
    return {
      policy: weights.map((weight) => weight / sum),
      value: Array.from(value.data.subarray(2 * i, 2 * i + 2)),
    };
  });
}
