import { tacticalProgram } from "./tactical_gpu_program.mjs";
import { exampleAt, tacticalBatches } from "./tactical_trainer.mjs";

const persistentScalars = 2;
const commandWords = 16;
const workgroupSize = 64;
const gpuQueueDepth = 4;

export async function openTacticalGpu() {
  const adapter = await globalThis.navigator?.gpu?.requestAdapter({ powerPreference: "high-performance" })
    .catch(() => null);
  if (adapter?.info?.isFallbackAdapter !== false) return null;
  const { maxBufferSize, maxStorageBufferBindingSize } = adapter.limits;
  const device = await adapter.requestDevice({ requiredLimits: { maxBufferSize, maxStorageBufferBindingSize } });
  const gpu = { device };
  device.addEventListener("uncapturederror", (event) => {
    event.preventDefault();
    gpu.error ??= event.error.message;
  });
  device.lost.then(({ message }) => { gpu.error ??= `device lost: ${message}`; });
  try {
    await prepareDevice(gpu, adapter.info);
    if (gpu.error !== undefined) throw new Error(gpu.error);
    return gpu;
  } catch (error) {
    device.destroy();
    throw error;
  }
}

async function prepareDevice(gpu, adapterInfo) {
  const { device } = gpu;
  const response = await fetch(new URL("./tactical_gpu.wgsl", import.meta.url));
  if (!response.ok) throw new Error("Could not load the Tactical WebGPU shader");
  const module = device.createShaderModule({ code: await response.text() });
  const { messages } = await module.getCompilationInfo();
  const errors = messages.filter(({ type }) => type === "error");
  if (errors.length) {
    throw new Error(errors.map(({ lineNum, linePos, message }) => `${lineNum}:${linePos} ${message}`).join("\n"));
  }
  const visibility = GPUShaderStage.COMPUTE;
  const bindLayout = device.createBindGroupLayout({ entries: [
    { binding: 0, visibility, buffer: { type: "storage" } },
    { binding: 1, visibility, buffer: { type: "storage" } },
    { binding: 2, visibility, buffer: { type: "read-only-storage" } },
    { binding: 3, visibility, buffer: { type: "uniform", hasDynamicOffset: true, minBindingSize: commandWords * 4 } },
  ] });
  const layout = device.createPipelineLayout({ bindGroupLayouts: [bindLayout] });
  const names = [
    "loadInput", "routeForward", "routeBackward", "denseForward", "denseInputGradient", "denseParameterGradient",
    "mechanicsPool", "mechanicsGradient", "rmsInverse", "rmsForward", "rmsInputGradient", "rmsParameterGradient",
    "attentionScores", "attentionWeights", "attentionMix", "attentionScoreGradient", "attentionGradient",
    "objective", "accumulateLoss", "clipGradient", "adam",
  ];
  const pipelines = new Map(await Promise.all(names.map(async (name) => [
    name, await device.createComputePipelineAsync({ layout, compute: { module, entryPoint: name } }),
  ])));
  const { vendor, architecture, device: adapterDevice, description } = adapterInfo;
  Object.assign(gpu, { bindLayout, pipelines, info: { vendor, architecture, device: adapterDevice, description } });
}

function tacticalGpuFrames(examples, indices) {
  return Array.from(indices, (index) => {
    const { inputs, labels } = exampleAt(examples, index);
    return { inputs, label: labels[0] };
  });
}

function* sequentialBatches(length, batchSize) {
  for (let start = 0; start < length; start += batchSize) {
    yield Int32Array.from({ length: Math.min(batchSize, length - start) }, (_, i) => start + i);
  }
}

export class TacticalGpuTrainer {
  constructor(gpu, schema, { weights, optimizer }, learningRate) {
    this.gpu = gpu;
    this.schema = schema;
    this.learningRate = learningRate;
    this.step = optimizer.step;
    this.weightsLength = weights.length;
    this.persistentWords = weights.length * 3 + persistentScalars;
    this.retired = [];
    this.buffers = {};
    const { device } = gpu;
    try {
      this.resize("values", this.persistentWords * 4,
        GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST | GPUBufferUsage.COPY_SRC);
      device.queue.writeBuffer(this.buffers.values, 0, weights);
      device.queue.writeBuffer(this.buffers.values, weights.byteLength, optimizer.first);
      device.queue.writeBuffer(this.buffers.values, weights.byteLength * 2, optimizer.second);
    } catch (error) {
      this.destroy();
      throw error;
    }
  }

  resize(name, bytes, usage) {
    const old = this.buffers[name];
    if (old?.size >= bytes) return false;
    const { device } = this.gpu;
    const limit = usage & GPUBufferUsage.STORAGE
      ? device.limits.maxStorageBufferBindingSize : device.limits.maxBufferSize;
    if (bytes > limit) throw new Error(`Tactical WebGPU ${name} requires ${bytes} bytes (device limit ${limit})`);
    const size = Math.min(limit, Math.max(256, 2 ** Math.ceil(Math.log2(bytes))));
    const buffer = device.createBuffer({ label: `Tactical ${name}`, size, usage });
    this.buffers[name] = buffer;
    if (old) {
      this.retired.push(old);
      if (name === "values") {
        const encoder = device.createCommandEncoder();
        encoder.copyBufferToBuffer(old, 0, buffer, 0, this.persistentWords * 4);
        device.queue.submit([encoder.finish()]);
      }
    }
    return true;
  }

  resetLoss() {
    this.gpu.device.queue.writeBuffer(this.buffers.values, (this.persistentWords - 1) * 4, new Float32Array(1));
  }

  async sync() {
    await this.gpu.device.queue.onSubmittedWorkDone();
    for (const buffer of this.retired.splice(0)) buffer.destroy();
    if (this.gpu.error !== undefined) throw new Error(this.gpu.error);
  }

  submit(frames, { training, step = training, loss = !training }) {
    const start = performance.now();
    const program = tacticalProgram(this.schema, frames, {
      training, adamStep: step ? ++this.step : 0, learningRate: this.learningRate, loss,
    });
    const packed = performance.now();
    const { device, bindLayout, pipelines } = this.gpu;
    const { queue } = device;
    const usage = GPUBufferUsage;
    const { commands } = program;
    const stride = Math.max(commandWords, device.limits.minUniformBufferOffsetAlignment / 4);
    const headers = new Uint32Array(commands.length * stride);
    const limit = device.limits.maxComputeWorkgroupsPerDimension;
    // The last command word is the row stride for dispatches that spill into Y.
    for (const [i, [, count, args]] of commands.entries()) {
      headers.set(args, i * stride);
      headers[i * stride + commandWords - 1] = Math.min(limit, Math.ceil(count / workgroupSize)) * workgroupSize;
    }
    const resized = [
      this.resize("values", program.size * 4, usage.STORAGE | usage.COPY_DST | usage.COPY_SRC),
      this.resize("grads", program.size * 4, usage.STORAGE | usage.COPY_DST | usage.COPY_SRC),
      this.resize("data", program.data.byteLength, usage.STORAGE | usage.COPY_DST),
      this.resize("commands", headers.byteLength, usage.UNIFORM | usage.COPY_DST),
    ].some(Boolean);
    const { values, grads, data, commands: uniforms } = this.buffers;
    if (resized) {
      this.bindGroup = device.createBindGroup({ layout: bindLayout, entries: [
        { binding: 0, resource: { buffer: values } },
        { binding: 1, resource: { buffer: grads } },
        { binding: 2, resource: { buffer: data } },
        { binding: 3, resource: { buffer: uniforms, size: commandWords * 4 } },
      ] });
    }
    queue.writeBuffer(data, 0, program.data);
    queue.writeBuffer(uniforms, 0, headers);
    const encoder = device.createCommandEncoder();
    // Empty sparse join and actor-effect segments have zero input.
    encoder.clearBuffer(values, this.persistentWords * 4, (program.size - this.persistentWords) * 4);
    if (training) encoder.clearBuffer(grads, 0, program.size * 4);
    const pass = encoder.beginComputePass();
    for (const [i, [name, count]] of commands.entries()) {
      if (!count) continue;
      pass.setPipeline(pipelines.get(name));
      pass.setBindGroup(0, this.bindGroup, [i * stride * 4]);
      const workgroups = Math.ceil(count / workgroupSize);
      pass.dispatchWorkgroups(Math.min(limit, workgroups), Math.ceil(workgroups / limit));
    }
    pass.end();
    queue.submit([encoder.finish()]);
    return { packMs: packed - start, submitMs: performance.now() - packed };
  }

  async batches(examples, batches, training, timing) {
    let count = 0;
    for (const batch of batches) {
      const start = performance.now();
      const frames = tacticalGpuFrames(examples, batch);
      const materializeMs = performance.now() - start;
      const { packMs, submitMs } = this.submit(frames, { training });
      timing?.(materializeMs + packMs, submitMs);
      if (++count % gpuQueueDepth === 0) await this.sync();
    }
    await this.sync();
  }

  async updateEpoch(examples, seed, batchSize, timing) {
    await this.batches(examples, tacticalBatches(examples.length, seed, batchSize), true, timing);
  }

  updateBatch(examples, batch) {
    this.submit(tacticalGpuFrames(examples, batch), { training: true });
    this.queuedBatches = (this.queuedBatches ?? 0) + 1;
    if (this.queuedBatches % gpuQueueDepth === 0) return this.sync();
  }

  async meanLoss(examples, batchSize = 16, timing) {
    this.resetLoss();
    await this.batches(examples, sequentialBatches(examples.length, batchSize), false, timing);
    const [loss] = await this.read("values", this.persistentWords - 1, 1);
    return loss / examples.length;
  }

  async epoch(examples, seed) {
    await this.updateEpoch(examples, seed);
    return this.meanLoss(examples);
  }

  async read(name, offset, length) {
    const { device } = this.gpu;
    const reader = device.createBuffer({
      size: length * 4, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ,
    });
    try {
      const encoder = device.createCommandEncoder();
      encoder.copyBufferToBuffer(this.buffers[name], offset * 4, reader, 0, length * 4);
      device.queue.submit([encoder.finish()]);
      await reader.mapAsync(GPUMapMode.READ);
      await this.sync();
      const values = new Float32Array(reader.getMappedRange()).slice();
      if (!values.every(Number.isFinite)) throw new Error(`Non-finite WebGPU ${name} readback`);
      return values;
    } finally {
      reader.destroy();
    }
  }

  async checkpoint() {
    const size = this.weightsLength;
    const state = await this.read("values", 0, size * 3);
    return {
      weights: state.subarray(0, size),
      optimizer: { step: this.step, first: state.subarray(size, 2 * size), second: state.subarray(2 * size) },
    };
  }

  destroy() {
    for (const buffer of [...Object.values(this.buffers), ...this.retired]) buffer.destroy();
  }
}
