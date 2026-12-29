import { randomUUID } from "node:crypto";
import { chmod, mkdir, open, rename, unlink } from "node:fs/promises";
import { dirname } from "node:path";
import { SpireError } from "./config.mjs";

export async function atomicWriteJson(filePath, data, errorCode, description) {
  const tempPath = `${filePath}.tmp-${randomUUID()}`;
  let handle;
  try {
    await mkdir(dirname(filePath), { recursive: true, mode: 0o700 });
    handle = await open(tempPath, "wx", 0o600);
    await handle.writeFile(`${JSON.stringify(data, null, 2)}\n`, "utf8");
    await handle.sync();
    await handle.close();
    handle = null;
    await chmod(tempPath, 0o600).catch(() => {});
    await rename(tempPath, filePath);
  } catch (error) {
    if (handle) await handle.close().catch(() => {});
    await unlink(tempPath).catch(() => {});
    throw new SpireError(errorCode, `${description} (${error.code ?? error.message}).`);
  }
}
