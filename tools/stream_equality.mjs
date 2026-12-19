// Stream-equality harness: compares the pure-GDScript Godot streaming parser
// against the reference @openuidev/lang-core 1.3.0 across hundreds of
// progressive streamed prefixes. Zero runtime dependency for Godot — this
// harness is a development-time proof tool only.
//
//   npm install --prefix tools --ignore-scripts
//   node tools/stream_equality.mjs [--strict]

import { execFileSync } from "node:child_process";
import { readFileSync, readdirSync, existsSync, mkdirSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const { createStreamingParser } = createRequire(import.meta.url)("@openuidev/lang-core");
process.chdir(fileURLToPath(new URL("../", import.meta.url)));
const GODOT = process.env.GODOT || (process.platform === "win32" ? "godot" : "./run-demo.sh");
const capture = process.argv.includes("--capture");
const replay = process.argv.includes("--replay");
const CHUNK = capture && process.argv.includes("--fine") ? 3 : 7;
const trace = [];

// ---------------------------------------------------------------------------
// Collect input programs: all streaming fixtures + grammar/evaluation samples
// + the 4 showcase demo programs.
// ---------------------------------------------------------------------------
const files = [];
function addDir(dir) {
  for (const item of readdirSync(dir, { withFileTypes: true })) {
    if (!item.isDirectory()) continue;
    const base = `${dir}/${item.name}`;
    files.push(`${base}/${existsSync(join(base, "chunks.json")) ? "chunks.json" : "input.oui"}`);
  }
}
addDir("tests/fixtures/1.0/streaming");
addDir("tests/fixtures/1.0/grammar");
addDir("tests/fixtures/1.0/evaluation");
for (const demo of ["1_hangar_director", "2_rpg_merchant", "3_charts_kitchensink", "4_ai_prompt"]) {
  const p = `demo/showcase/${demo}.oui`;
  files.push(p);
}
if (replay) {
  // The model supplies only input strings. Paths and commands are fixed locally.
  files.length = 0;
  for (const file of JSON.parse(readFileSync(".streamscope/replay-files.json", "utf8"))) {
    if (!/^\.streamscope\/replay\/\d+-\d+\/chunks\.json$/.test(file)) throw new Error("Unexpected probe path");
    files.push(file);
  }
}

// ---------------------------------------------------------------------------
// 1) Godot dump (single headless run for all files).
// ---------------------------------------------------------------------------
const res = files.map((f) => "res://" + f);
const out = execFileSync(GODOT, ["--headless", "--path", ".", "--script", "res://tools/stream_dump.gd", "--", ...res], {
  encoding: "utf8",
  maxBuffer: 256 * 1024 * 1024,
  env: { ...process.env, OPENUI_DUMP_CHUNK: String(CHUNK) },
  timeout: 120000,
});
if (!out.includes("DUMP_DONE")) throw new Error("Godot did not complete the stream dump");
// The last push and end_stream have the same offset but different validation rules.
const godotFacts = new Map();
for (const line of out.split("\n")) {
  if (!line.startsWith("{")) continue;
  const f = JSON.parse(line);
  const key = `${f.file}:${f.prefix}:${f.final}`;
  if (godotFacts.has(key)) throw new Error(`Duplicate checkpoint: ${key}`);
  godotFacts.set(key, f);
}

// ---------------------------------------------------------------------------
// 2) lang-core reference, same chunking.
// ---------------------------------------------------------------------------
const fixtureLib = JSON.parse(readFileSync("tests/fixtures/1.0/library.json", "utf8"));
const stdLib = JSON.parse(readFileSync("addons/openui/spec/standard_library.json", "utf8"));

function libFor(file) {
  return file.startsWith("demo/") ? stdLib.schema : fixtureLib.schema;
}

function walkTypes(node, out) {
  if (!node || typeof node !== "object") return;
  if (node.type === "element") {
    out.push(node.typeName);
    for (const v of Object.values(node.props || {})) {
      if (Array.isArray(v)) for (const e of v) walkTypes(e, out);
      else walkTypes(v, out);
    }
    return;
  }
  if (Array.isArray(node)) {
    for (const e of node) walkTypes(e, out);
  }
}

function normLc(r) {
  const tree = [];
  walkTypes(r.root, tree);
  return {
    stmts: r.meta.statementCount,
    incomplete: !!r.meta.incomplete,
    unresolved: [...r.meta.unresolved].sort(),
    orphaned: [...r.meta.orphaned].sort(),
    errors: r.meta.errors.map((e) => String(e.code)).sort(),
    has_root: r.root != null,
    tree,
  };
}

const pushed = { total: 0, matched: 0 };
const completed = { total: 0, matched: 0 };
const mismatchSamples = [];

for (const file of files) {
  const text = readFileSync(file, "utf8");
  const sp = createStreamingParser(libFor(file), "Stack");
  const chars = Array.from(text); // Godot String offsets are Unicode code points, not UTF-16 units.
  const chunks = file.endsWith("/chunks.json") ? JSON.parse(text) :
    Array.from({ length: Math.ceil(chars.length / CHUNK) }, (_, i) =>
      chars.slice(i * CHUNK, (i + 1) * CHUNK).join(""));
  const checkpoints = [];
  if (capture) trace.push({ file, chunks, checkpoints });
  let prefix = 0;
  function compare(r, final) {
    const lc = normLc(r);
    const key = `res://${file}:${prefix}:${final}`;
    const gd = godotFacts.get(key);
    if (!gd) throw new Error(`Missing Godot checkpoint: ${key}`);
    godotFacts.delete(key);
    if (capture) {
      const godot = Object.fromEntries(Object.keys(lc).map(field => [field, gd[field]]));
      checkpoints.push({ prefix, final, reference: lc, godot, publishedRoot: gd.published_root });
    }
    const stats = final ? completed : pushed;
    stats.total++;
    const diffs = [];
    for (const key of ["stmts", "incomplete", "has_root"]) {
      if (lc[key] !== gd[key]) diffs.push(`${key}: lc=${JSON.stringify(lc[key])} gd=${JSON.stringify(gd[key])}`);
    }
    for (const key of ["unresolved", "orphaned", "errors", "tree"]) {
      if (JSON.stringify(lc[key]) !== JSON.stringify(gd[key])) {
        diffs.push(`${key}: lc=${JSON.stringify(lc[key]).slice(0, 160)} gd=${JSON.stringify(gd[key]).slice(0, 160)}`);
      }
    }
    if (diffs.length > 0) {
      if (final || mismatchSamples.length < 8) mismatchSamples.push({ file, prefix, final, diffs });
    } else stats.matched++;
  }
  for (const chunk of chunks) {
    prefix += Array.from(chunk).length;
    compare(sp.push(chunk), false);
  }
  compare(sp.getResult(true), true);
}

if (godotFacts.size || !pushed.total || completed.total !== files.length) {
  throw new Error("Incomplete or inconsistent checkpoint coverage");
}
if (capture) {
  mkdirSync(".streamscope", { recursive: true });
  const name = replay ? "replay" : `trace-${CHUNK}`;
  writeFileSync(`.streamscope/${name}.json`, JSON.stringify({ pushed, completed, trace }) + "\n");
}
console.log(JSON.stringify({ pushed, completed }));
for (const m of mismatchSamples) {
  console.log("---", m.file, m.final ? "final" : "prefix", m.prefix);
  for (const d of m.diffs) console.log("   ", d);
}
if ((!replay && completed.matched !== completed.total) ||
    (process.argv.includes("--strict") && pushed.matched !== pushed.total)) process.exitCode = 1;
