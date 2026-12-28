import { spawn, spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { existsSync } from "node:fs";
import { resolve } from "node:path";

const project = resolve(import.meta.dirname, "..");
let child;
let lines;
let pending = [];
let compiling;

async function start() {
  if (child && child.exitCode === null) return;
  const builds = ["dev", "test", "prod"].map((env) => resolve(project, `_build/${env}/lib/spire_swarm/ebin`));
  let ebin = builds.find((path) => existsSync(resolve(path, "Elixir.SpireSwarm.NodeBridge.beam")));
  if (!ebin) {
    if (!compiling) {
      compiling = new Promise((resolveCompile, rejectCompile) => {
        const result = spawnSync("mix", ["compile"], {
          cwd: project,
          env: { ...process.env, MIX_OS_CONCURRENCY_LOCK: "0" },
          encoding: "utf8",
        });
        if (result.status !== 0) {
          rejectCompile(new Error(result.stderr || result.stdout || result.error?.message || "Unable to compile OTP bridge"));
        } else {
          resolveCompile();
        }
      }).finally(() => { compiling = null; });
    }
    await compiling;
    ebin = builds.find((path) => existsSync(resolve(path, "Elixir.SpireSwarm.NodeBridge.beam")));
  }
  if (!ebin) throw new Error("Compiled SpireSwarm.NodeBridge was not found");

  child = spawn("elixir", ["-pa", ebin, "-e", "SpireSwarm.NodeBridge.loop()"], {
    cwd: project,
    stdio: ["pipe", "pipe", "inherit"],
  });
  lines = createInterface({ input: child.stdout });
  lines.on("line", (line) => {
    const item = pending.shift();
    if (!item) return;
    try { item.resolve(JSON.parse(line)); } catch (error) { item.reject(error); }
    if (pending.length === 0) setBridgeRef(false);
  });
  child.on("error", (error) => failPending(error));
  child.on("exit", (code) => {
    child = undefined;
    lines?.close();
    failPending(new Error(`OTP bridge exited (${code ?? "signal"})`));
  });
}

function setBridgeRef(active) {
  if (!child) return;
  const method = active ? "ref" : "unref";
  child[method]();
  child.stdin[method]?.();
  child.stdout[method]?.();
}

function failPending(error) {
  for (const item of pending.splice(0)) item.reject(error);
}

async function controlCall(request) {
  await start();
  return new Promise((resolveCall, rejectCall) => {
    pending.push({ resolve: resolveCall, reject: rejectCall });
    setBridgeRef(true);
    child.stdin.write(`${JSON.stringify(request)}\n`, (error) => {
      if (error) {
        const item = pending.pop();
        item?.reject(error);
      }
    });
  });
}

export const otpControlVm = Object.freeze({ controlCall });

export async function otpWireMessage(type, body) {
  const { ok, message, error } = await otpControlVm.controlCall(["wire_message", type, body]);
  if (!ok) throw new Error(error);
  return message;
}

export const otpRoundId = (series, round) => otpControlVm.controlCall(["format_id", "round", series, round]);
export const otpEvalId = (series, round) => otpControlVm.controlCall(["format_id", "eval", series, round]);
export const otpFinalEvalId = (series, role) => otpControlVm.controlCall(["format_id", "final_eval", series, role]);
