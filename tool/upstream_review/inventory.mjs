// Read-only source check. Run against an extracted upstream webclient, without npm.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, resolve } from "node:path";

const root = resolve(process.argv[2] ?? ".", "app");
const source = (path) =>
  readFileSync(join(root, path), "utf8").replace(/\r\n/g, "\n");
const files = readdirSync(root, { recursive: true })
  .map((n) => n.replaceAll("\\", "/"))
  .filter((n) => /\.tsx?$/.test(n))
  .sort();
const hash = createHash("sha256");
const routes = [];
for (const file of files) {
  const text = source(file);
  hash.update(file).update("\0").update(text).update("\0");
  if (file.endsWith(".tsx"))
    text.split("\n").forEach((line, i) => {
      if (/<Route\b/.test(line)) routes.push([file, i + 1]);
    });
}
const digest = hash.digest("hex");
console.log(
  files.length,
  "source files,",
  routes.length,
  "route declarations,",
  digest
);
assert.equal(
  digest,
  "d1c33f3922688a639a030dfe7f7fbfc08bbe77934683e388de6dc9f703216d0b",
  "The webclient changed. Review the diff before reusing the route map."
);
const doc = readFileSync(
  new URL("../../REVIEW-3.1.md", import.meta.url),
  "utf8"
);
const ledger = new Set();
for (const line of doc.split("\n").filter((l) => /^\| [A-Z]+\d\d \|/.test(l))) {
  const [, id, condition, file, native, evidence, gap] = line
    .split("|")
    .map((v) => v.trim());
  assert(!ledger.has(id), id);
  assert(condition && native && evidence && gap, id);
  if (!["AI10", "AI15"].includes(id)) statSync(join(root, file));
  ledger.add(id);
}
for (const [prefix, count] of Object.entries({
  A: 10,
  D: 10,
  J: 17,
  R: 8,
  AI: 15,
})) {
  for (let i = 1; i <= count; i++)
    assert(ledger.has(prefix + String(i).padStart(2, "0")), prefix + i);
}
assert.equal(ledger.size, 60);
const coverage = doc
  .split("\n")
  .filter((line) => /^\| \d+–\d+ \|/.test(line))
  .map((line) => {
    const [, range, target] = line.split("|").map((v) => v.trim());
    for (const id of target.match(/\b[A-Z]+\d\d\b/g) ?? [])
      assert(ledger.has(id), id);
    return range.split("–").map(Number);
  });
for (const [file, line] of routes) {
  if (file === "Core.tsx")
    assert.equal(
      coverage.filter(([a, b]) => line >= a && line <= b).length,
      1,
      "Unmapped or double counted route at " + line
    );
  else assert(doc.includes(file), "Unmapped nested router " + file);
}
console.log(
  ledger.size,
  "unique review IDs. Route mapping and referenced source paths verified."
);

// Compare identifiers only. Presence cannot prove behavior or provider overrides.
const registry = source("UCX/UcxView.tsx")
  .split("const baseComponents: UcxComponentRegistry = {")[1]
  .split("\n};")[0];
const names = new Set(
  [...registry.matchAll(/(?:^|},)    (\w+):/gm)].map((m) => m[1])
);
assert.equal(names.size, 54);
assert.match(source("Stacks/StackView.tsx"), /stack_machines: ctx/);
names.add("stack_machines");
names.add("tutorial_wizard_action"); // Child action interpreted by the wizard.
const nativeFields = readFileSync("lib/provider_form.dart", "utf8")
  .split("static const inputs = {")[1]
  .split("final routeHistory")[0];
const native = new Set([...nativeFields.matchAll(/'(\w+)'/g)].map((m) => m[1]));
assert.deepEqual(native, names);
if (process.argv[3]) {
  const pkg = resolve(process.argv[3]);
  const emitted = new Set();
  for (const name of readdirSync(pkg).filter(
    (n) => n.endsWith(".go") && !n.endsWith("_test.go")
  )) {
    const text = readFileSync(join(pkg, name), "utf8");
    for (const match of text.matchAll(/Component:\s+"(\w+)"/g))
      emitted.add(match[1]);
  }
  assert.deepEqual(emitted, native);
  console.log("Matched provider toolkit component literals.");
}
console.log(
  names.size,
  "UCX identifiers mapped, including stack machines and wizard actions."
);
