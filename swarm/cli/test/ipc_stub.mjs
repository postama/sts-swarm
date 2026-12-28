import { createIpcServer, sendIpcRequest } from "../ipc.mjs";

export async function serveIpcStub(socketPath, onAction = async (request) => ({ ok: true, ...request })) {
  const server = await createIpcServer(socketPath, onAction);
  return {
    request: (action, params) => sendIpcRequest(socketPath, action, { params }),
    close: () => server.close(),
  };
}
