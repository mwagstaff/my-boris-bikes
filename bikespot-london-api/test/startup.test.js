const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const net = require("node:net");
const { spawn } = require("node:child_process");
const { once } = require("node:events");
const { generateKeyPairSync } = require("node:crypto");

test("server boots and registers history after Express initialization", { timeout: 15000 }, async (t) => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "bikespot-startup-"));
  const probe = net.createServer();
  probe.listen(0, "127.0.0.1");
  await once(probe, "listening");
  const port = probe.address().port;
  await new Promise(resolve => probe.close(resolve));
  const key = path.join(directory, "test-key");
  const { privateKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
  fs.writeFileSync(key, privateKey.export({ type: "pkcs8", format: "pem" }));
  const receiptsPath = path.join(directory, "arrivals.json");
  const oldToken = "dd".repeat(32);
  fs.writeFileSync(receiptsPath, JSON.stringify([["restored-event", { storedAt: Date.now(),
    returnDismissal: { token: oldToken, buildType: "development", at: Date.now() - 1000 } }]]));
  const preload = path.join(directory, "offline.cjs");
  const pushes = path.join(directory, "pushes.jsonl");
  fs.writeFileSync(preload, `
    global.fetch = async () => { throw new Error("Offline startup test"); };
    const { EventEmitter } = require("node:events");
    require("node:http2").connect = () => Object.assign(new EventEmitter(), {
      close() {},
      request(headers) {
        const stream = new EventEmitter();
        stream.end = payload => {
          require("node:fs").appendFileSync(${JSON.stringify(pushes)}, JSON.stringify({ headers, payload: JSON.parse(payload) }) + "\\n");
          stream.emit("response", { ":status": 200 });
          stream.emit("end");
        };
        return stream;
      }
    });
  `);
  const child = spawn(process.execPath, ["--require", preload, require.resolve("../server.js")], {
    // No production credentials, persisted sessions or external requests.
    env: { PATH: process.env.PATH, PORT: String(port), APNS_KEY_PATH: key, LOG_DIR: directory,
      COMPLICATION_TOKENS_PATH: path.join(directory, "tokens.json"),
      DOCK_OVERRIDES_PATH: path.join(directory, "overrides.json"),
      ARRIVAL_RECEIPTS_PATH: path.join(directory, "arrivals.json") },
    stdio: ["ignore", "pipe", "pipe"],
  });
  let output = "";
  child.stdout.on("data", data => { output += data; });
  child.stderr.on("data", data => { output += data; });
  try {
    let ready = false;
    for (let i = 0; i < 80; i++) {
      assert.equal(child.exitCode, null, output);
      try {
        const health = await fetch(`http://127.0.0.1:${port}/healthcheck`);
        if (health.ok) { ready = true; break; }
      } catch {}
      await new Promise(resolve => setTimeout(resolve, 100));
    }
    assert.ok(ready, output);
    const history = await fetch(`http://127.0.0.1:${port}/journey-history?deviceId=startup-test`);
    // No database is configured; a registered handler returns 503, not an Express 404.
    assert.equal(history.status, 503);
    await t.test("a restored expiry dismisses only the original card", () => {
      const [sent] = fs.readFileSync(pushes, "utf8").trim().split("\n").map(line => JSON.parse(line));
      assert.equal(sent.headers[":path"], `/3/device/${oldToken}`);
      assert.equal(sent.payload.aps.event, "end");
      assert.equal(sent.payload.aps["dismissal-date"], sent.payload.aps.timestamp);
      assert.equal(new Map(JSON.parse(fs.readFileSync(receiptsPath))).get("restored-event").returnDismissal, undefined);
    });
    await t.test("arrival detaches the exact journey session and persists its dismissal deadline", async () => {
      const device = "aa".repeat(32);
      const token = "bb".repeat(32);
      const post = async (endpoint, body) => {
        const response = await fetch(`http://127.0.0.1:${port}/live-activity/${endpoint}`, {
          method: "POST",
          headers: { "Content-Type": "application/json", "X-Device-Token": device },
          body: JSON.stringify(body),
        });
        assert.equal(response.status, 200);
        return response.json();
      };
      const dockId = "BikePoints_112";
      await post("start", { dockId, buildType: "development", pushToken: token,
        adHocJourneyId: "outbound", scheduledJourneyPhase: "end" });
      const event = { dockId, arrivalEventId: "test-arrival-event-123", pushToken: token,
        completedJourneyId: "outbound", returnOfferExpiresAt: Math.floor(Date.now() / 1000) + 1800 };
      assert.equal((await post("arrive", { ...event, completedJourneyId: "different-trip" })).endedCount, 0);
      assert.equal((await post("arrive", event)).endedCount, 1);
      const receipts = new Map(JSON.parse(fs.readFileSync(path.join(directory, "arrivals.json"))));
      assert.deepEqual(receipts.get(event.arrivalEventId).returnDismissal,
        { token, buildType: "development", at: event.returnOfferExpiresAt * 1000 });
      const newToken = "cc".repeat(32);
      await post("start", { dockId, buildType: "development", pushToken: newToken,
        adHocJourneyId: "return", scheduledJourneyPhase: "start" });
      assert.equal((await post("arrive", event)).duplicate, true);
      assert.equal((await post("arrive", { ...event, arrivalEventId: "test-arrival-event-456", pushToken: newToken })).endedCount, 0);
    });
    assert.equal(child.exitCode, null, output);
  } finally {
    if (child.exitCode === null) {
      child.kill("SIGTERM");
      await once(child, "exit");
    }
    fs.rmSync(directory, { recursive: true, force: true });
  }
});
