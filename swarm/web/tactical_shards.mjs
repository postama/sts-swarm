import { materializeFrame } from "./experience_inputs.mjs";
import { tacticalBatches } from "./tactical_trainer.mjs";

export function tacticalShardGradient(trainer, frames, dictionaryEntries) {
  trainer.gradient.fill(0);
  for (const { packed, label } of frames) {
    trainer.forward(materializeFrame(packed, dictionaryEntries), [label], true);
  }
  return { gradient: trainer.gradient.slice(), count: frames.length };
}

export function sumTacticalGradients(target, shards) {
  target.set(shards[0].gradient);
  let count = shards[0].count;
  for (const { gradient, count: shardCount } of shards.slice(1)) {
    for (let i = 0; i < target.length; i++) target[i] += gradient[i];
    count += shardCount;
  }
  return count;
}

function requestGradient(worker, weights, frames) {
  return new Promise((resolve, reject) => {
    worker.onerror = (event) => reject(new Error(event.message || "Tactical gradient worker failed"));
    worker.onmessageerror = () => reject(new Error("Invalid Tactical gradient reply"));
    worker.onmessage = ({ data }) => {
      if (data.error) {
        reject(new Error(data.error));
      } else if (data.count !== frames.length || !(data.gradient instanceof Float32Array) ||
                 data.gradient.length !== weights.length) {
        reject(new Error("Tactical shard returned the wrong gradient shape or example count"));
      } else {
        resolve(data);
      }
    };
    worker.postMessage({ weights, frames });
  });
}

export class TacticalShardPool {
  constructor(count, trainer, dictionaryEntries) {
    this.workers = Array.from({ length: count }, () => {
      const worker = new Worker(new URL("./tactical_shard_worker.mjs", import.meta.url), { type: "module" });
      worker.postMessage({ schema: trainer.schema, dictionaryEntries });
      return worker;
    });
  }

  async update(trainer, examples, batch) {
    const shardCount = Math.min(this.workers.length, batch.length);
    const pending = [];
    for (let shard = 0; shard < shardCount; shard++) {
      const start = Math.floor(shard * batch.length / shardCount);
      const end = Math.floor((shard + 1) * batch.length / shardCount);
      const frames = Array.from(batch.subarray(start, end), (index) => examples.refs[index]);
      pending.push(requestGradient(this.workers[shard], trainer.weights, frames));
    }
    // Promise.all keeps partition order even when shards finish out of order.
    const shards = await Promise.all(pending);
    const count = sumTacticalGradients(trainer.gradient, shards);
    trainer.step(1 / count);
  }

  async train(trainer, examples, seed, batchSize) {
    for (const batch of tacticalBatches(examples.length, seed, batchSize)) {
      await this.update(trainer, examples, batch);
    }
  }

  async epoch(trainer, examples, seed, batchSize) {
    await this.train(trainer, examples, seed, batchSize);
    return trainer.meanLoss(examples);
  }

  close() {
    for (const worker of this.workers) worker.terminate();
  }
}
