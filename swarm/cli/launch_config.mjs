import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { campaignCharacters, maxSeriesRounds } from "../web/protocol.mjs";
import { defaultArchitecture } from "../web/tactical_schema.mjs";
import { SpireError } from "./config.mjs";

const HEX64 = /^[0-9a-f]{64}$/;
const MAX_CHUNKS = 1024;
const MAX_EVAL_RUNS = 256;
const MAX_LABEL_LENGTH = 48;

export const ALLOWED_LAUNCH_CONFIG_KEYS = Object.freeze([
  "launchMode",
  "initSeed",
  "starting",
  "label",
  "character",
  "ascension",
  "rounds",
  "runsPerRound",
  "startSeed",
  "simulations",
  "learningRate",
  "width",
  "layers",
  "heads",
  "evalRuns",
  "evalStartSeed",
  "strategicReplayRounds",
  "tacticalReplayRounds",
]);

const ALLOWED_KEYS_SET = new Set(ALLOWED_LAUNCH_CONFIG_KEYS);

function checkIntRange(issues, obj, key, { min, max, fallback, required = false, even = false }) {
  const present = Object.hasOwn(obj, key) && obj[key] !== undefined;
  if (!present) {
    if (required) {
      issues.push({ field: key, code: "REQUIRED", message: `${key} is required.` });
      return undefined;
    }
    return fallback;
  }
  const value = obj[key];
  if (!Number.isSafeInteger(value) || value < min || (max !== undefined && value > max)) {
    const range = max !== undefined ? `between ${min} and ${max}` : `>= ${min}`;
    issues.push({ field: key, code: "INVALID_RANGE", message: `${key} must be an integer ${range}.` });
    return undefined;
  }
  if (even && value % 2 !== 0) {
    issues.push({ field: key, code: "INVALID_VALUE", message: `${key} must be an even integer.` });
    return undefined;
  }
  return value;
}

export function validateLaunchConfigObject(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new SpireError("INVALID_LAUNCH_CONFIG", "Launch config must be a JSON object.", {
      issues: [{ field: "$", code: "INVALID_TYPE", message: "Launch config must be a JSON object." }],
    });
  }

  const issues = [];
  const unknown = Object.keys(raw).filter((key) => !ALLOWED_KEYS_SET.has(key)).sort();
  for (const key of unknown) {
    issues.push({
      field: key,
      code: "UNKNOWN_FIELD",
      message: `Unsupported launch config field '${key}'.`,
    });
  }

  const launchMode = raw.launchMode;
  if (launchMode !== "fresh" && launchMode !== "resume") {
    issues.push({
      field: "launchMode",
      code: "INVALID_VALUE",
      message: "launchMode must be 'fresh' or 'resume'.",
    });
  }

  let initSeed;
  let starting;
  if (launchMode === "fresh") {
    if (Object.hasOwn(raw, "starting") && raw.starting !== undefined) {
      issues.push({
        field: "starting",
        code: "FORBIDDEN_FIELD",
        message: "starting is only valid when launchMode is 'resume'.",
      });
    }
    initSeed = checkIntRange(issues, raw, "initSeed", {
      min: 0,
      max: Number.MAX_SAFE_INTEGER,
      required: true,
    });
  } else if (launchMode === "resume") {
    if (Object.hasOwn(raw, "initSeed") && raw.initSeed !== undefined) {
      issues.push({
        field: "initSeed",
        code: "FORBIDDEN_FIELD",
        message: "initSeed is only valid when launchMode is 'fresh'.",
      });
    }
    if (typeof raw.starting !== "string" || !raw.starting.trim()) {
      issues.push({
        field: "starting",
        code: "REQUIRED",
        message: "starting must be 'latest' or a 64-character lowercase hex checkpoint revision.",
      });
    } else {
      const trimmed = raw.starting.trim();
      if (trimmed !== "latest" && !HEX64.test(trimmed)) {
        issues.push({
          field: "starting",
          code: "INVALID_VALUE",
          message: "starting must be 'latest' or a 64-character lowercase hex checkpoint revision.",
        });
      } else {
        starting = trimmed;
      }
    }
  }

  let label;
  if (Object.hasOwn(raw, "label") && raw.label !== undefined && raw.label !== null) {
    if (typeof raw.label !== "string") {
      issues.push({ field: "label", code: "INVALID_TYPE", message: "label must be a string." });
    } else {
      const trimmed = raw.label.trim();
      if (trimmed.length > MAX_LABEL_LENGTH) {
        issues.push({
          field: "label",
          code: "INVALID_RANGE",
          message: `label must be at most ${MAX_LABEL_LENGTH} characters.`,
        });
      } else if (trimmed.length > 0) {
        label = trimmed;
      }
    }
  }

  let character = "all";
  if (Object.hasOwn(raw, "character") && raw.character !== undefined) {
    if (typeof raw.character !== "string" || (raw.character !== "all" && !campaignCharacters.includes(raw.character))) {
      issues.push({
        field: "character",
        code: "INVALID_VALUE",
        message: `character must be 'all' or one of: ${campaignCharacters.join(", ")}.`,
      });
    } else {
      character = raw.character;
    }
  }

  const ascension = checkIntRange(issues, raw, "ascension", { min: 0, max: 13, fallback: 0 });
  const rounds = checkIntRange(issues, raw, "rounds", { min: 1, max: maxSeriesRounds, fallback: 3 });
  const runsPerRound = checkIntRange(issues, raw, "runsPerRound", { min: 1, max: MAX_CHUNKS, fallback: 8 });
  const startSeed = checkIntRange(issues, raw, "startSeed", { min: 0, max: Number.MAX_SAFE_INTEGER, fallback: 101 });
  const simulations = checkIntRange(issues, raw, "simulations", { min: 1, max: 64, fallback: 4 });

  let learningRate = 0.003;
  if (Object.hasOwn(raw, "learningRate") && raw.learningRate !== undefined) {
    if (typeof raw.learningRate !== "number" || !Number.isFinite(raw.learningRate) ||
        raw.learningRate < 1e-5 || raw.learningRate > 0.1) {
      issues.push({
        field: "learningRate",
        code: "INVALID_RANGE",
        message: "learningRate must be a finite number between 0.00001 and 0.1.",
      });
    } else {
      learningRate = raw.learningRate;
    }
  }

  const width = checkIntRange(issues, raw, "width", {
    min: 8,
    max: 128,
    even: true,
    fallback: launchMode === "fresh" ? defaultArchitecture.width : undefined,
  });
  const layers = checkIntRange(issues, raw, "layers", {
    min: 1,
    max: 4,
    fallback: launchMode === "fresh" ? defaultArchitecture.layers : undefined,
  });
  const heads = checkIntRange(issues, raw, "heads", {
    min: 1,
    max: 8,
    fallback: launchMode === "fresh" ? defaultArchitecture.heads : undefined,
  });
  if (width !== undefined && heads !== undefined && width % heads !== 0) {
    issues.push({
      field: "heads",
      code: "INVALID_VALUE",
      message: "heads must divide width evenly.",
    });
  }

  const evalRuns = checkIntRange(issues, raw, "evalRuns", { min: 0, max: MAX_EVAL_RUNS, fallback: 8 });
  const evalStartSeed = checkIntRange(issues, raw, "evalStartSeed", {
    min: 0,
    max: Number.MAX_SAFE_INTEGER,
    fallback: evalRuns === 0 ? 0 : 1_000_000,
  });

  const strategicReplayRounds = checkIntRange(issues, raw, "strategicReplayRounds", { min: 1, max: 1, fallback: 1 });
  const tacticalReplayRounds = checkIntRange(issues, raw, "tacticalReplayRounds", { min: 3, max: 3, fallback: 3 });

  if (issues.length > 0) {
    const summary = issues.length === 1
      ? issues[0].message
      : `Launch config has ${issues.length} validation errors: ${issues[0].message}`;
    throw new SpireError("INVALID_LAUNCH_CONFIG", summary, { issues });
  }

  return {
    launchMode,
    ...(launchMode === "fresh" ? { initSeed } : { starting }),
    ...(label !== undefined ? { label } : {}),
    character,
    ascension,
    rounds,
    runsPerRound,
    startSeed,
    simulations,
    learningRate,
    ...(width !== undefined ? { width } : {}),
    ...(layers !== undefined ? { layers } : {}),
    ...(heads !== undefined ? { heads } : {}),
    evalRuns,
    evalStartSeed,
    strategicReplayRounds,
    tacticalReplayRounds,
  };
}

export function toManifestLaunchConfig(validated) {
  return {
    launch_mode: validated.launchMode,
    ...(validated.launchMode === "fresh"
      ? { starting: "fresh", init_seed: validated.initSeed }
      : {
        starting: validated.starting,
        ...(validated.starting !== "latest" ? { parent_model_revision: validated.starting } : {}),
      }),
    character: validated.character,
    ascension: validated.ascension,
    rounds: validated.rounds,
    chunk_count: validated.runsPerRound,
    start_seed: validated.startSeed,
    simulations: validated.simulations,
    learning_rate: validated.learningRate,
    ...(validated.width !== undefined ? { width: validated.width } : {}),
    ...(validated.layers !== undefined ? { layers: validated.layers } : {}),
    ...(validated.heads !== undefined ? { heads: validated.heads } : {}),
    eval_runs: validated.evalRuns,
    eval_start_seed: validated.evalStartSeed,
    strategic_replay_rounds: validated.strategicReplayRounds,
    tactical_replay_rounds: validated.tacticalReplayRounds,
    ...(validated.label !== undefined ? { label: validated.label } : {}),
  };
}

export async function loadLaunchConfigFile(configPath) {
  if (typeof configPath !== "string" || !configPath.trim()) {
    throw new SpireError("BAD_ARGS", "Missing --config PATH for 'experiments preview'.");
  }
  const absPath = resolve(configPath);
  let text;
  try {
    text = await readFile(absPath, "utf8");
  } catch (error) {
    throw new SpireError("INVALID_LAUNCH_CONFIG", `Cannot read launch config file (${error.code ?? "error"}).`);
  }
  let parsed;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new SpireError("INVALID_LAUNCH_CONFIG", "Launch config file is not valid JSON.");
  }
  return validateLaunchConfigObject(parsed);
}
