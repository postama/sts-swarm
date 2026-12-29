import { randomUUID } from "node:crypto";
import { chmod, mkdir, open, rename, unlink } from "node:fs/promises";
import { dirname } from "node:path";
import { SpireError } from "./config.mjs";

export async function atomicWriteJson(filePath, data, errorCode, description) {
  await mkdir(dirname(filePath), { recursive: true, mode: 0o700 });
  const contents = `${JSON.stringify(data, null, 2)}\n`;
  const tempPath = `${filePath}.tmp-${randomUUID()}`;
  let handle;
  try {
    handle = await open(tempPath, "wx", 0o600);
    await handle.writeFile(contents, "utf8");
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
