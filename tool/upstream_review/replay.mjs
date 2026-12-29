// Run from the Flutter checkout with the path to a disposable, dependency-installed webclient.
import { execFileSync } from "node:child_process";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { resolve, join } from "node:path";
import { pathToFileURL } from "node:url";
import { performance } from "node:perf_hooks";

const root = resolve(process.argv[2] ?? ".");
const api = join(root, "app", "Authentication", "HttpClientInstance.ts");
assert(readFileSync(api).length > 0);
const require = createRequire(join(root, "package.json"));
const { chromium } = require("playwright");
const { build } = await import(pathToFileURL(require.resolve("vite")));
const stub =
  "const fixtureWallet = " +
  readFileSync(
    new URL("../../test/fixtures/received_wallet.json", import.meta.url),
    "utf8"
  ) +
  ";\n" +
  readFileSync(new URL("./transport.js", import.meta.url), "utf8");
let installed = false;
const bundle = await build({
  root,
  logLevel: "error",
  publicDir: false,
  plugins: [
    {
      name: "fixture-transport",
      enforce: "pre",
      load(id) {
        if (resolve(id) !== api) return;
        installed = true;
        return stub;
      },
    },
  ],
  build: { write: false },
});
assert(installed, "The fixture transport did not replace the client");
const assets = new Map();
for (const result of [bundle].flat()) {
  for (const entry of result.output)
    assets.set(
      "/" + entry.fileName,
      entry.type === "chunk" ? entry.code : entry.source
    );
}
const browser = await chromium.launch({
  executablePath: process.env.CHROMIUM_PATH,
  args: ["--disable-background-networking"],
});
try {
  const ctx = await browser.newContext({
    serviceWorkers: "block",
    viewport: { width: 1180, height: 800 },
  });
  const origin = "https://fixture.invalid";
  const frames = JSON.parse(
    execFileSync("dart", ["tool/upstream_review/conversation.dart"])
  );
  const source = readFileSync(join(root, "app/UCX/protocol.ts"), "utf8");
  const code = require("node:module").stripTypeScriptTypes(source, {
    mode: "transform",
  });
  const { decodeFrame, encodeFrame, valueToPlain } = await import(
    "data:text/javascript;base64," + Buffer.from(code).toString("base64")
  );
  const decode = (key) => decodeFrame(Buffer.from(frames[key], "base64"));
  assert.deepEqual(JSON.parse(decode("hello").sysHello), { jobId: "123" });
  assert.equal(
    valueToPlain(decode("input").modelInput.value),
    "Æ🔬".repeat(3000)
  );
  const official = [
    decode("open"),
    decode("deny"),
    {
      opcode: 19,
      modelPatch: { changes: { userInput: decode("input").modelInput.value } },
    },
  ].map((frame, i) =>
    Buffer.from(encodeFrame({ ...frame, seq: i + 1 })).toString("base64")
  );
  execFileSync("dart", ["tool/upstream_review/conversation.dart", "verify"], {
    input: JSON.stringify(official) + "\n",
  });
  const answer = decode("answer").uiEvent;
  assert.deepEqual(valueToPlain(answer.value), {
    granted: false,
    threadId: "test",
  });
  let denials = 0,
    sends = 0,
    connections = 0;
  const uploads = [];
  let converted, documentSent;
  const downloaded = new Promise((resolve) => (converted = resolve));
  const received = new Promise((resolve) => (documentSent = resolve));
  const within = (promise) =>
    Promise.race([
      promise,
      new Promise((_, reject) =>
        setTimeout(
          () =>
            reject(new Error("Fixture timed out after " + uploads.join(", "))),
          8000
        ).unref()
      ),
    ]);
  let connected;
  const reconnected = new Promise((resolve) => {
    connected = resolve;
  });
  await ctx.routeWebSocket("**/*", (ws) => {
    if (ws.url() !== "wss://fixture.invalid/inference/playground")
      return ws.close();
    ws.onMessage((data) => {
      if (typeof data === "string") {
        assert.equal(data, "fixture");
        ws.send("OK");
      } else if (data[0] === 1) {
        ws.send(Buffer.from(frames.open, "base64"));
        if (++connections > 1) connected();
      } else if (data[0] === 32) {
        const { rpcPayload, rpcRequestName, seq } = decodeFrame(data);
        const command = rpcRequestName.replace(/^inferenceAttachment/, "");
        assert.ok(
          ["Create", "Append", "ConvertToMarkdown", "Delete"].includes(command)
        );
        uploads.push(command);
        if (command === "Append") {
          assert.equal(valueToPlain(rpcPayload.id), "sample-1");
          assert.equal(
            Buffer.from(valueToPlain(rpcPayload.data)).toString(),
            "%PDF-1.6"
          );
        }
        const id =
          command === "Create"
            ? "sample-1"
            : command === "ConvertToMarkdown"
            ? "converted"
            : null;
        ws.send(
          Buffer.from(
            encodeFrame({
              opcode: 33,
              seq: uploads.length + 10,
              replyToSeq: seq,
              rpcStatus: 0,
              rpcPayload: id ? { id: { kind: 4, string: id } } : {},
            })
          )
        );
      } else if (
        data[0] === 17 &&
        decodeFrame(data).uiEvent.nodeId === "chatComposer"
      ) {
        const payload = valueToPlain(decodeFrame(data).uiEvent.value);
        if (payload.prompt === "Summarize") {
          assert.deepEqual(payload.attachments, [
            {
              attachmentId: "sample-1",
              fileName: "notes.pdf",
              text: "Synthetic speaker · Test sentence",
              url: "",
              kind: "text",
            },
          ]);
          documentSent();
          return;
        }
        assert.deepEqual(valueToPlain(decodeFrame(data).uiEvent.value), {
          prompt: "Synthetic prompt",
          attachments: [],
        });
        sends++;
        ws.close({ code: 1011, reason: "Synthetic disconnect" });
      } else if (
        data[0] === 17 &&
        data.includes("internetPermissionResponse")
      ) {
        assert.deepEqual(decodeFrame(data).uiEvent, answer);
        denials++;
        ws.send(Buffer.from(frames.deny, "base64"));
      }
    });
  });
  await ctx.route("**/*", async (r) => {
    const url = new URL(r.request().url());
    if (url.origin !== origin || r.request().method() !== "GET")
      return r.abort();
    if (
      url.pathname === "/api/inference/attachments/download" &&
      url.searchParams.get("id") === "converted"
    ) {
      await r.fulfill({
        contentType: "text/markdown",
        body: "Synthetic speaker · Test sentence",
      });
      converted();
      return;
    }
    const file = r.request().isNavigationRequest()
      ? "/index.html"
      : url.pathname;
    const asset = assets.get(file);
    if (asset === undefined) return r.abort();
    const contentType =
      {
        js: "text/javascript",
        css: "text/css",
        html: "text/html",
        svg: "image/svg+xml",
        woff2: "font/woff2",
      }[file.split(".").pop()] ?? "application/octet-stream";
    return r.fulfill({ contentType, body: Buffer.from(asset) });
  });
  const errors = [];
  for (const [route, initial, action, after] of [
    [
      "grants?type=applicantInitiated&projectId=nlp",
      ["Select grant giver(s)", "Research fund", "Another fund"],
      "Split GPU quota",
      [
        "GPU-hours requested from Research fund",
        "GPU-hours requested from Another fund",
      ],
    ],
    ["applications/shell/23/0", [], "Ctrl+B c and Enter", []],
    [
      "grants?id=17",
      ["Fixture comment", "Another message"],
      "Fixture comment",
      ["Fixture comment"],
    ],
    [
      "inference/playground",
      ["Check the queue for Training", "Allow internet access?"],
      "Don't allow",
      ["Check the queue for Training"],
    ],
    [
      "usage?usageV2",
      ["Compute report", "25,000", "11.67", "GPU-hours"],
      "Compute report",
      ["Upcoming quota drop", "expires with no renewal in place"],
    ],
    [
      "allocations/received?allocationV2",
      ["Received allocations", "11.67", "24,988.33", "25,000"],
      "GPU",
      ["GPU-hours", "Expiring"],
    ],
    [
      "allocations/received",
      ["Your allocations", "0K / 25K GPU-hours (0%)"],
      "Compute",
      ["Your allocations"],
    ],
    [
      "users/settings",
      ["User settings"],
      "Active sessions",
      ["Session created at", "192.0.2.1", "Invalidate all sessions"],
    ],
    [
      "jobs?scopeReview",
      ["Other run"],
      "Other run",
      ["Run again", "Properties"],
    ],
    [
      "jobs?capacity",
      ["Training"],
      "Training",
      ["Run again", "Rename", "Properties"],
    ],
    ["jobs", ["Training"], "Training", ["Run again", "Rename", "Properties"]],
    [
      "files?path=%2F32",
      ["archive", "big", "empty", "denied", "small"],
      "Size",
      ["archive", "big"],
    ],
    [
      "usage",
      ["No reports available"],
      "No report selected",
      ["No results found"],
    ],
    [
      "grants/outgoing",
      ["17: Personal workspace of alex"],
      "17: Personal workspace of alex",
      ["Grant applications sent"],
    ],
    [
      "inference/models",
      ["Fixture model", "Comparison model"],
      "Fixture model",
      ["Grounded answers", "0%", "87%", "0.00012", "0.00015"],
    ],
  ]) {
    const page = await ctx.newPage();
    if (route === "jobs?capacity")
      await page.addInitScript(() => {
        window.ipCapacity = true;
      });
    if (route === "jobs?scopeReview")
      await page.addInitScript(() => {
        window.scopedJobs = [];
      });
    page.on("pageerror", () => errors.push(route));
    page.setDefaultTimeout(7500);
    await page.goto(origin + "/app/" + route, {
      waitUntil: "domcontentloaded",
    });
    async function visible(labels) {
      for (const text of labels)
        await page
          .getByText(text)
          .filter({ visible: true })
          .first()
          .waitFor({ state: "visible" });
    }
    await visible(initial);
    if (route === "grants?id=17") {
      assert.equal(await page.locator("[data-comment-id='71']").count(), 1);
      assert.equal(await page.locator("[data-comment-id='70']").count(), 0);
    }

    if (route === "inference/playground") {
      const field = page.getByPlaceholder("Ask anything");
      await field.fill("Synthetic prompt");
      await field.press("Enter");
      await Promise.race([
        reconnected,
        new Promise((_, reject) => {
          setTimeout(
            () => reject(new Error("Chat did not reconnect")),
            12000
          ).unref();
        }),
      ]);
      await visible(initial);
      assert.equal(sends, 1);
      console.log(
        JSON.stringify({
          sends,
          connections,
          restoredDraft: (await field.inputValue()) === "Synthetic prompt",
        })
      );
    }
    const start = performance.now();
    if (route.startsWith("grants?type=")) {
      assert.equal(await page.locator("select").first().inputValue(), "nlp");
      for (const fund of ["Research fund", "Another fund"])
        await page.getByText(fund, { exact: true }).first().click();
      const amounts = page.locator('input[id^="alpha/GPU/"]');
      await amounts.first().waitFor();
      assert.equal(await amounts.count(), 2);
      assert.equal(await page.locator("textarea").count(), 4);
      for (const [i, n] of ["10000", "15000"].entries()) {
        assert.equal(await amounts.nth(i).inputValue(), "");
        await amounts.nth(i).fill(n);
        await page
          .locator("textarea")
          .nth(2 * i)
          .fill("Orchard progress");
        await page
          .locator("textarea")
          .nth(2 * i + 1)
          .fill("Evaluate across seasons");
      }
      assert.deepEqual(
        await amounts.evaluateAll((items) => items.map((i) => Number(i.value))),
        [10000, 15000]
      );
      assert.equal(
        await page.evaluate(() => window.attemptedGrantSubmission === true),
        false
      );
    } else if (route === "applications/shell/23/0") {
      await page.waitForFunction(() => Array.isArray(window.shellInput));
      await page.locator(".xterm-helper-textarea").first().focus();
      for (const key of ["Control+b", "c", "Enter"])
        await page.keyboard.press(key);
      const shell = await page.evaluate(() => ({
        request: window.shellRequest,
        input: window.shellInput.join(""),
      }));
      assert.equal(shell.input, "\x02c\r");
      assert.deepEqual(shell.request.items, [
        { id: "23", rank: 0, sessionType: "SHELL" },
      ]);
    } else await page.getByText(action, { exact: true }).first().click();
    await visible(after);
    const elapsed = Math.round(performance.now() - start);
    if (route.startsWith("files?")) {
      // Allow the upstream non-blocking folder-size retry to complete.
      await page.waitForFunction(() => window.folderRequests?.length >= 2);
      const requests = await page.evaluate(() => window.folderRequests);
      assert(requests.every((path) => path === "/32"));
      await visible(["2.05 KB", "500 B", "0 B"]);
      const table = await page.locator("body").innerText();
      assert(!table.includes("3.07 KB"));
      console.log(
        JSON.stringify({ rootRequests: requests.length, subfolderRequests: 0 })
      );
      const transferStart = performance.now();
      await page
        .getByText("archive", { exact: true })
        .first()
        .click({ button: "right" });
      await page.getByText("Transfer to...", { exact: true }).first().click();
      await page.getByTitle("Project storage", { exact: true }).click();
      await page.getByTitle("Shared data", { exact: true }).click();
      const transfer = page.getByRole("button", {
        name: "Transfer",
        exact: true,
      });
      await transfer.waitFor({ state: "visible" });
      assert.equal(
        await page.evaluate(() => window.folderTransfers?.length ?? 0),
        0
      );
      await transfer.click();
      await page.waitForFunction(() => window.folderTransfers?.length === 1);
      const transfers = await page.evaluate(() => window.folderTransfers);
      assert.deepEqual(transfers, [
        {
          type: "bulk",
          items: [
            {
              sourcePath: "/32/archive",
              destinationPath: "/34/Results/archive",
            },
          ],
        },
      ]);
      console.log(
        JSON.stringify({
          crossProviderTransferMs: Math.round(
            performance.now() - transferStart
          ),
          transferRequests: transfers.length,
        })
      );
    }
    if (route === "jobs?scopeReview") {
      const scopes = await page.evaluate(() => [...new Set(window.scopedJobs)]);
      assert.deepEqual(scopes, ["personal"]);
      assert.equal(
        await page.getByText("Training", { exact: true }).count(),
        0
      );
      console.log(JSON.stringify({ initialWorkspaceCount: scopes.length }));
    }
    if (route === "jobs" || route === "jobs?capacity") {
      await page.getByText("Run again", { exact: true }).first().click();
      await visible(["Job information", "ReviewGPU", "GPU-hours", "Submit"]);
      const location = new URL(page.url());
      assert.equal(location.pathname, "/app/jobs/create");
      assert.equal(location.searchParams.get("import"), "23");
      for (const value of ["Training", "/32/Large", "/Corpus/Large"]) {
        await page.waitForFunction(
          (expected) =>
            Array.from(document.querySelectorAll("input")).some(
              (input) => input.value === expected
            ),
          value
        );
      }
      const folderStart = performance.now();
      await page.getByPlaceholder("No directory selected").last().click();
      await page.getByTitle("Project storage", { exact: true }).click();
      await page.getByTitle("Shared data", { exact: true }).click();
      await visible(["Results"]);
      await page.getByRole("button", { name: "Use", exact: true }).click();
      await page.waitForFunction(() =>
        ["/32/Large", "/34/Results", "/Shared data/Results", "Training"].every(
          (value) =>
            Array.from(document.querySelectorAll("input")).some(
              (i) => i.value === value
            )
        )
      );
      const queries = await page.evaluate(() => window.fileQueries);
      assert(
        queries.some(([path, scope]) => path === "/34" && scope === "storage")
      );
      assert(
        queries.every(([path, scope]) => path !== "/34" || scope === "storage")
      );
      await visible(["My workspace", "ReviewGPU"]);
      console.log(
        JSON.stringify({
          crossProjectFolderMs: Math.round(performance.now() - folderStart),
          retainedSource: true,
        })
      );
      const startProvisioning = performance.now();
      const ip = page.getByPlaceholder("No public IP selected").first();
      await page.locator("#reservation-hours").fill("7");
      await ip.click();
      await page.getByText("Create public IP", { exact: true }).first().click();
      await visible(["Configure the firewall"]);
      assert.equal(
        await page.getByText("Create", { exact: true }).last().isEnabled(),
        false
      );
      const rate = (await page.locator("body").innerText())
        .split("\n")
        .find((label) =>
          label.includes(
            route === "jobs?capacity" ? "Quota based" : "Credits/day"
          )
        );
      assert.ok(rate);
      await page
        .locator('form input[type="number"][max="65535"]')
        .first()
        .fill("8443");
      await page
        .locator("form")
        .filter({ has: page.locator('input[max="65535"]') })
        .last()
        .locator('button[type="submit"]')
        .click();
      await page.getByText("Create", { exact: true }).last().click();
      await visible(["192.0.2.1"]);
      await page.getByText("Use", { exact: true }).last().click();
      await page.waitForFunction(() =>
        Array.from(document.querySelectorAll("input")).some(
          (e) => e.value === "192.0.2.1"
        )
      );
      const receipt = await page.evaluate(() => ({
        ip: window.addresses,
        rules: window.ruleChanges,
        hours: document.querySelector("#reservation-hours").value,
        id: document.querySelector("#app-param-network0").value,
        inputs: Array.from(document.querySelectorAll("input")).map(
          (i) => i.value
        ),
        balance: document.body.innerText.match(/Balance[ \t]+([^\n]+)/)?.[1],
        submitted: window.attemptedSubmission === true,
      }));
      assert.equal(receipt.ip.length, 1);
      assert.equal(receipt.ip[0].items[0].product.id, "address");
      assert.deepEqual(receipt.rules, [
        {
          type: "bulk",
          items: [
            {
              id: "71",
              firewall: {
                openPorts: [{ start: 8443, end: 8443, protocol: "TCP" }],
              },
            },
          ],
        },
      ]);
      assert.equal(receipt.hours, "7");
      assert.equal(receipt.id, "71");
      assert.equal(receipt.balance, "24,988.33");
      await visible(["My workspace", "ReviewGPU"]);
      assert(
        receipt.inputs.includes(
          JSON.stringify({
            provider: "fixture",
            category: "GPU",
            id: "ReviewGPU",
          })
        )
      );
      for (const path of ["/32/Large", "/34/Results"])
        assert(receipt.inputs.includes(path));
      assert.equal(receipt.submitted, false);
      console.log(
        JSON.stringify({
          rate,
          provisionMs: Math.round(performance.now() - startProvisioning),
          hours: receipt.hours,
          balance: receipt.balance,
          resourceWrites: receipt.ip.length + receipt.rules.length,
          submitted: receipt.submitted,
        })
      );
    }
    if (route === "inference/playground") {
      await page
        .getByText("Allow internet access?")
        .waitFor({ state: "hidden" });
      assert.equal(denials, 1);
      assert.equal(sends, 1);
      await page
        .locator("input[type=file]")
        .last()
        .setInputFiles({
          name: "notes.pdf",
          mimeType: "application/pdf",
          buffer: Buffer.from("%PDF-1.6"),
        });
      await within(downloaded);
      await visible(["notes.pdf"]);
      await page.getByText("Extracting text").waitFor({ state: "hidden" });
      const composer = page.getByPlaceholder("Ask anything");
      await composer.fill("Summarize");
      await composer.press("Enter");
      await within(received);
      assert.deepEqual(uploads, ["Create", "Append", "ConvertToMarkdown"]);
      console.log(JSON.stringify({ uploads, convertedDocumentSent: true }));
    }
    const text = await page.locator("body").innerText();

    assert(!text.includes("An error occurred"));
    console.log(
      JSON.stringify({
        route,
        action,
        elapsedMs: elapsed,
        invalidNumericLabels: (text.match(/\bNaN\b/g) ?? []).length,
      })
    );
    await page.close();
  }
  assert.deepEqual(errors, []);
} finally {
  await browser.close();
}
