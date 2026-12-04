import { randomUUID } from "node:crypto";
import { stat, link, mkdir, readFile, readdir, unlink, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { Readable } from "node:stream";
import { durabilityPath, handleDurability } from "./durability.mjs";

export function diskStore(directory) {
  return {
    async has(key) {
      try {
        return (await stat(join(directory, key))).isFile();
      } catch (error) {
        if (error.code !== "ENOENT") throw error;
        return false;
      }
    },
    async get(key) {
      try {
        return await readFile(join(directory, key));
      } catch (error) {
        if (error.code !== "ENOENT") throw error;
        return null;
      }
    },
    async create(key, bytes) {
      const filename = join(directory, key);
      const temporary = join(dirname(filename), `.tmp-${randomUUID()}`);
      await mkdir(dirname(filename), { recursive: true });
      await writeFile(temporary, bytes, { flag: "wx", flush: true });
      try {
        await link(temporary, filename);
        return true;
      } catch (error) {
        if (error.code !== "EEXIST") throw error;
        return false;
      } finally {
        await unlink(temporary);
      }
    },
    async list(prefix) {
      const base = join(directory, prefix);
      try {
        const entries = await readdir(base, { recursive: true, withFileTypes: true });
        const files = entries.filter((entry) => entry.isFile() && !entry.name.startsWith(".tmp-"));
        return Promise.all(files.map(async ({ parentPath, name }) => {
          const filename = join(parentPath, name);
          return [filename.slice(base.length), await readFile(filename, "utf8")];
        }));
      } catch (error) {
        if (error.code !== "ENOENT") throw error;
        return [];
      }
    },
  };
}

export function localDurability(directory) {
  const store = diskStore(directory);
  return async (request, response) => {
    const url = new URL(request.url, "http://localhost");
    if (!durabilityPath(url.pathname)) return false;
    const init = { method: request.method, headers: request.headers };
    if (request.method === "PUT") {
      init.body = Readable.toWeb(request);
      init.duplex = "half";
    }
    const result = await handleDurability(new Request(url, init), store);
    response.writeHead(result.status, Object.fromEntries(result.headers));
    response.end(result.body ? Buffer.from(await result.arrayBuffer()) : undefined);
    return true;
  };
}
