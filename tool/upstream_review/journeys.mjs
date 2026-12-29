// Run from the app root with Flutter on PATH. Only the synthetic journeys are selected.
import { spawnSync } from "node:child_process";
import assert from "node:assert/strict";
const journeys = new Map([
  ["Find a failed run in 18", 5],
  ["A dropped file waits", 1],
  ["Largest folder to file preview", 1],
  ["Size sorts files with recursive folder totals", 1],
  ["Quota drop to scoped renewal", 20],
  ["New IP survives", 1],
  ["existing sessions rank", 1],
  ["touch keyboard and control keys", 1],
  ["Eight GPUs retain", 5],
  ["Workspace chat reload", 5],
  ["Grant comment confirms", 1],
]);
const files = [
  "paired_journey",
  "drive_sizes",
  "grant_renewal",
  "launch_editor",
  "embedded_terminal",
  "alerts_telemetry",
  "workspace_300",
];
const run = spawnSync(
  "flutter",
  [
    "test",
    "--no-pub",
    "--machine",
    "--concurrency=1",
    "--name",
    Array.from(journeys.keys()).join("|"),
    ...files.map((f) => "test/" + f + "_test.dart"),
  ],
  { encoding: "utf8", maxBuffer: 8 * 1024 * 1024 }
);
if (run.error) throw run.error;
assert.equal(
  run.status,
  0,
  "Journey run failed. Run flutter test --no-pub to inspect the full suite."
);
const tests = new Map(),
  samples = new Map();
for (const line of run.stdout.split("\n")) {
  if (!line.startsWith("{")) continue;
  const event = JSON.parse(line);
  if (event.type === "testStart")
    tests.set(event.test.id, { start: event.time, name: event.test.name });
  if (event.type !== "testDone" || event.hidden) continue;
  const { name, start } = tests.get(event.testID);
  const key = Array.from(journeys.keys()).find((k) => name.startsWith(k));
  assert.ok(key);
  assert.equal(event.skipped, false);
  assert.equal(event.result, "success");
  const group = samples.get(key) ?? [];
  group.push(event.time - start);
  samples.set(key, group);
}
for (const [name, n] of journeys) {
  const values = samples.get(name);
  assert.equal(values?.length, n, name);
  console.log(
    name,
    n,
    "passed",
    Math.min(...values),
    "-",
    Math.max(...values),
    "ms"
  );
}
