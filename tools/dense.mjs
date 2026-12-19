import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { createInterface } from "node:readline";
import { Readable } from "node:stream";
import { createStreamingParser } from "@openuidev/lang-core";

const read = path => JSON.parse(readFileSync(path, "utf8"));
const equal = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// Walk component types in property order, as in the original equality harness.
function normalize(result) {
  const tree = [];
  function visit(value) {
    if (Array.isArray(value)) value.forEach(visit);
    else if (value?.type === "element") {
      tree.push(value.typeName);
      Object.values(value.props ?? {}).forEach(visit);
    }
  }
  visit(result.root);
  const meta = result.meta;
  return {
    stmts: meta.statementCount, incomplete: !!meta.incomplete,
    unresolved: [...meta.unresolved].sort(), orphaned: [...meta.orphaned].sort(),
    errors: meta.errors.map(e => String(e.code)).sort(), has_root: result.root != null, tree,
  };
}

export function denseCapture(width) {
  const original = read(".streamscope/trace-7.json").trace;
  const paths = original.map(({ file }) => `res://${file}`);
  const output = execFileSync(process.env.GODOT || (process.platform === "win32" ? "godot" : "./run-demo.sh"),
    ["--headless", "--path", ".", "--script", "res://tools/dense_dump.gd", "--", String(width), ...paths],
    { encoding: "utf8", timeout: 180000, maxBuffer: 128 * 1024 * 1024 });
  assert(output.includes("DUMP_DONE"));
  const rows = output.split("\n").filter(l => l.startsWith("{")).map(s => JSON.parse(s));
  const fixture = read("tests/fixtures/1.0/library.json").schema;
  const standard = read("addons/openui/spec/standard_library.json").schema;
  let cursor = 0;
  const pushed = { total: 0, matched: 0 }, completed = { total: 0, matched: 0 };
  const trace = original.map(({ file, chunks: source }) => {
    const parser = createStreamingParser(file.startsWith("demo/") ? standard : fixture, "Stack");
    const chars = Array.from(source.join(""));
    const chunks = [], checkpoints = [];
    function record(result, prefix, final) {
      const row = rows[cursor++];
      assert(row.file === `res://${file}` && row.prefix === prefix && row.final === final);
      const reference = normalize(result);
      const godot = Object.fromEntries(Object.keys(reference).map(k => [k, row[k]]));
      const tally = final ? completed : pushed;
      tally.total++;
      if (equal(reference, godot)) tally.matched++;
      checkpoints.push({ prefix, final, reference, godot, publishedRoot: row.published_root });
    }
    for (let i = 0; i < chars.length; i += width) {
      const chunk = chars.slice(i, i + width).join("");
      chunks.push(chunk);
      record(parser.push(chunk), Math.min(i + width, chars.length), false);
    }
    record(parser.getResult(true), chars.length, true);
    return { file, chunks, checkpoints };
  });
  assert.equal(cursor, rows.length);
  assert.equal(completed.total, original.length);
  console.log({ width, pushed, completed });
  writeFileSync(`.streamscope/trace-${width}.json`, JSON.stringify({ pushed, completed, trace }) + "\n");
}

export async function streamAnswer(prompt, model, schema) {
  assert(process.env.SUBQ_API_KEY, "Set SUBQ_API_KEY privately");
  const response = await fetch("https://api.subq.ai/v1/chat/completions", {
    method: "POST", redirect: "error", signal: AbortSignal.timeout(1200000),
    headers: { Authorization: `Bearer ${process.env.SUBQ_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model, reasoning_effort: "low", max_tokens: 24000, messages: [{ role: "user", content: prompt }],
      stream: true, stream_options: { include_usage: true },
      response_format: { type: "json_schema", json_schema: { name: "boundary_review", strict: true, schema } },
    }),
  });
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    throw new Error(`SubQ HTTP ${response.status}: ${body.error?.code} ${body.error?.message?.slice(0, 300)}`);
  }
  let content = "", usage, reason;
  for await (const line of createInterface({ input: Readable.fromWeb(response.body), crlfDelay: Infinity })) {
    if (!line.startsWith("data:")) continue;
    const data = line.slice(5).trim();
    if (data === "[DONE]") break;
    const event = JSON.parse(data);
    if (event.error) throw new Error(`Stream error: ${event.error.code} ${event.error.message?.slice(0,200)}`);
    const choice = event.choices?.[0];
    content += choice?.delta?.content ?? "";
    reason = choice?.finish_reason ?? reason;
    usage = event.usage ?? usage;
  }
  assert.equal(reason, "stop");
  assert(Number.isSafeInteger(usage?.prompt_tokens) && usage.prompt_tokens > 0);
  return { inputTokens: usage.prompt_tokens, analysis: JSON.parse(content) };
}
