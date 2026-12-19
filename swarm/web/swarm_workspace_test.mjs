import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { attachRelay } from "../signaling/local.mjs";
import { launchCampaign, openAdmin, reports, waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";

const { values } = parseArgs({ options: { headless: { type: "boolean" }, "skip-build": { type: "boolean" }, chrome: { type: "string" } } });
if (!values.headless) throw new Error("Run with --headless");
const artifacts = process.env.SWARM_WORKSPACE_ARTIFACTS;
if (artifacts) await mkdir(artifacts, { recursive: true });

const service = await serve(await loadSwarmAssets(values["skip-build"]), { attach: attachRelay });
try {
  await withChrome(values.chrome, async (devtools) => {
    const { tab: admin, workerUrl } = await openAdmin(devtools, service.origin, "workspace");
    const evaluate = (tab, code) => devtools.evaluate(tab.sessionId, code);
    const click = (tab, selector) => waitFor(() => evaluate(tab, `(() => {
      const element = document.querySelector(${JSON.stringify(selector)});
      if (!element || element.disabled) return false;
      element.click();
      return true;
    })()`), `enabled ${selector}`, 5000);
    const until = (tabs, description, test) => waitFor(async () => {
      const states = await reports(devtools, tabs);
      return test(states) && states;
    }, description, 45_000);
    async function enter(tab, selector) {
      await devtools.call("Page.bringToFront", {}, tab.sessionId);
      await devtools.call("Emulation.setFocusEmulationEnabled", { enabled: true }, tab.sessionId);
      await evaluate(tab, `document.querySelector(${JSON.stringify(selector)}).focus()`);
      assert.equal(await evaluate(tab, `document.activeElement.matches(${JSON.stringify(selector)})`), true);
      for (const type of ["keyDown", "keyUp"]) {
        await devtools.call("Input.dispatchKeyEvent", {
          type, key: " ", code: "Space", windowsVirtualKeyCode: 32,
        }, tab.sessionId);
      }
    }
    const media = (tab, theme) => devtools.call("Emulation.setEmulatedMedia", {
      features: [{ name: "prefers-color-scheme", value: theme }, { name: "prefers-reduced-motion", value: "reduce" }],
    }, tab.sessionId);
    async function viewport(tab, width, height, theme) {
      await devtools.call("Emulation.setDeviceMetricsOverride", {
        width, height, deviceScaleFactor: 1, mobile: width === 390,
      }, tab.sessionId);
      await media(tab, theme);
      await waitFor(() => evaluate(tab, `innerWidth === ${width} && document.documentElement.dataset.theme === "${theme}"`),
        `${width}px ${theme} layout`);
      assert.equal(await evaluate(tab, "document.documentElement.scrollWidth <= innerWidth"), true);
    }
    async function screenshot(tab, name) {
      if (!artifacts) return;
      const { data } = await devtools.call("Page.captureScreenshot", { format: "png" }, tab.sessionId);
      await writeFile(join(artifacts, `${name}.png`), Buffer.from(data, "base64"));
    }

    await click(admin, "#show-swarm");
    assert.equal(await evaluate(admin, `swarmStatus().workers === 0 && !!document.querySelector("#start-contributing:enabled")`), true);
    await click(admin, "#swarm-diagnostics summary");
    await waitFor(() => evaluate(admin, 'document.querySelector("#swarm-diagnostics").innerText.includes("0 active · 0 pending")'), "OTP queue readout");
    await click(admin, "#swarm-diagnostics summary");

    const peers = [];
    for (const slots of [1, 2]) {
      const { browserContextId } = await devtools.call("Target.createBrowserContext");
      const url = new URL(workerUrl);
      url.searchParams.set("workers", String(slots));
      peers.push(await devtools.open(url.href, undefined, { browserContextId }));
      await until([admin], "advertised worker capacity", ([state]) => state.activeWorkers === (slots === 1 ? 1 : 3));
    }
    const tabs = [admin, ...peers];
    await until(tabs, "three peer sessions in the mesh", ([a, b, c]) =>
      a.connected === 2 && b.connected === 2 && c.connected === 2 && b.workers === 1 && c.workers === 2);
    assert.equal(await evaluate(admin, 'document.querySelectorAll(".device-node").length'), 3);
    assert.equal(await evaluate(peers[0], '!document.querySelector("#launch, #invite, #show-settings, #swarm-diagnostics")'), true);

    await evaluate(admin, `const input = document.querySelector("#worker-count");
      input.value = "1"; input.dispatchEvent(new Event("change", { bubbles: true }))`);
    await click(admin, "#start-contributing");
    await until(tabs, "local and remote capacity together", ([a]) =>
      a.workers === 1 && a.activeWorkers === 4 && new Set(a.compute.map(({ peerId }) => peerId)).size === 3);
    await click(admin, "#stop-contributing");
    await until(tabs, "control mode restored", ([a]) => !a.workers && a.activeWorkers === 3);

    // Hold real blob parts briefly so the OTP queue has observable active and pending work.
    for (const peer of peers) {
      await evaluate(peer, `(() => {
        const send = RTCDataChannel.prototype.send;
        const held = [];
        RTCDataChannel.prototype.send = function (message) {
          if (typeof message === "string" && JSON.parse(message).type === "blob_part") {
            held.push([this, message]);
          } else {
            send.call(this, message);
          }
        };
        window.releasePrefetchParts = () => {
          RTCDataChannel.prototype.send = send;
          for (const [channel, message] of held) {
            if (channel.readyState === "open") send.call(channel, message);
          }
        };
      })()`);
    }

    await click(admin, "#show-experiments");
    await launchCampaign(devtools, admin, 48);
    await until([admin], "first live run and an active lease", ([state]) => state.leaseCount && state.simsPerSec > 0);
    await click(admin, "#show-swarm");
    await until([admin], "live history with multiple completed runs", ([a]) => a.results.length >= 5 && a.leaseCount > 0);
    let queue;
    await waitFor(async () => {
      await click(admin, "#swarm-diagnostics summary");
      queue = await waitFor(() => evaluate(admin, `document.querySelector("#swarm-diagnostics details").innerText
        .match(/([0-9]+) active · ([0-9]+) pending/)?.slice(1)`), "sampled local queue", 3000);
      await click(admin, "#swarm-diagnostics summary");
      return queue.every((count) => Number(count) > 0);
    }, "OTP-owned active and pending experience requests", 8000).catch((error) => {
      throw new Error(`${error.message} (last sample: ${queue?.join(", ")})`, { cause: error });
    });
    for (const peer of peers) await evaluate(peer, "window.releasePrefetchParts()");
    await evaluate(admin, 'window.scrollTo({ top: 0, behavior: "instant" })');
    await devtools.call("Performance.enable", {}, admin.sessionId);
    const before = await devtools.call("Performance.getMetrics", {}, admin.sessionId);
    await viewport(admin, 1440, 1000, "light");
    await screenshot(admin, "swarm-desktop-light");
    await viewport(admin, 768, 1024, "dark");
    await screenshot(admin, "swarm-tablet-dark");
    await viewport(admin, 390, 844, "dark");
    await screenshot(admin, "swarm-mobile-dark");
    await evaluate(admin, 'document.querySelector(".topology").scrollIntoView({ block: "start", behavior: "instant" })');
    await screenshot(admin, "swarm-mobile-network-dark");
    await evaluate(admin, 'window.scrollTo({ top: 0, behavior: "instant" })');
    await viewport(admin, 390, 640, "light");
    assert.equal(await evaluate(admin, 'document.querySelector("#start-contributing").getBoundingClientRect().bottom < innerHeight - 55'), true);
    await screenshot(admin, "swarm-mobile-short-light");
    await viewport(peers[1], 390, 844, "light");
    await screenshot(peers[1], "swarm-contributor-light");
    await viewport(peers[0], 900, 850, "dark");
    await screenshot(peers[0], "swarm-contributor-dark");
    const after = await devtools.call("Performance.getMetrics", {}, admin.sessionId);
    const metric = ({ metrics }, name) => metrics.find(({ name: key }) => key === name)?.value;
    console.log(JSON.stringify({
      rendererTaskMs: Math.round(1000 * (metric(after, "TaskDuration") - metric(before, "TaskDuration"))),
      sampleMs: Math.round(1000 * (metric(after, "Timestamp") - metric(before, "Timestamp"))),
    }));

    await viewport(admin, 1440, 1000, "light");
    await enter(admin, ".device-node:not(.observer)");
    await waitFor(() => evaluate(admin, '!!document.querySelector(".device-node[aria-pressed=true]")'), "keyboard selection", 5000);

    await enter(peers[0], "#enter-screensaver");
    await waitFor(() => evaluate(peers[0], 'document.fullscreenElement !== null && document.querySelector("#screensaver").open'), "fullscreen screensaver", 5000);
    await evaluate(peers[0], "document.exitFullscreen()");
    await waitFor(() => evaluate(peers[0], '!document.querySelector("#screensaver").open'), "screensaver exit", 5000);
    await click(peers[0], "#stop-contributing");
    await until(tabs, "paused capacity removed", ([a, b]) => a.activeWorkers === 2 && b.workers === 0);
    await click(peers[0], "#start-contributing");
    await until(tabs, "resumed capacity", ([a, b]) => a.activeWorkers === 3 && b.workers === 1);
    await evaluate(peers[0], `const input = document.querySelector("#worker-count");
      input.value = "3"; input.dispatchEvent(new Event("change", { bubbles: true }))`);
    await click(peers[0], 'button:not([id]):has(+ #stop-contributing)');
    await until(tabs, "slot restart", ([a, b]) => a.activeWorkers === 5 && b.workers === 3);

    await devtools.close(peers[0]);
    await until([admin], "disconnected capacity removed", ([a]) => a.activeWorkers === 2 && a.connected === 1);
    await waitFor(() => evaluate(admin, 'document.querySelectorAll(".device-node").length === 2'), "disconnected node removed");
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const late = await devtools.open(`${service.origin}/?room=workspace&admin=${await evaluate(admin, "swarmStatus().publicKey")}`,
      undefined, { browserContextId });
    await until([late], "late browser gets metadata while compute remains off", ([a]) => !a.workers && a.results.length > 0);
    console.log("Workspace verified with two isolated contributors, live campaign activity, and a late observer.");
  });
} finally {
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  service.server.close();
}
