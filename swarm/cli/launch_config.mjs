import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { SpireError } from "./config.mjs";

export function assertLaunchConfigObject(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new SpireError("INVALID_LAUNCH_CONFIG", "Launch config must be a JSON object.", {
      issues: [{ field: "$", code: "INVALID_TYPE", message: "Launch config must be a JSON object." }],
    });
  }
  return raw;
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
  return assertLaunchConfigObject(parsed);
}
