// Stream-equality harness: compares the pure-GDScript Godot streaming parser
// against the reference @openuidev/lang-core 1.3.0 across hundreds of
// progressive streamed prefixes. Zero runtime dependency for Godot — this
// harness is a development-time proof tool only.
//
//   node tools/stream_equality.mjs

import { execFileSync } from "node:child_process";
import { readFileSync, readdirSync, existsSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const LANG_CORE = "/Users/danielgrace/Documents/Software Engineering/Hackathon/agentshield/node_modules/@openuidev/lang-core/dist/index.mjs";
const GODOT = "/Applications/Godot.app/Contents/MacOS/Godot";
const CHUNK = 7;

const { createStreamingParser } = await import(LANG_CORE);

// ---------------------------------------------------------------------------
// Collect input programs: all streaming fixtures + grammar/evaluation samples
// + the 4 showcase demo programs.
// ---------------------------------------------------------------------------
const files = [];
function addDir(dir) {
  if (!existsSync(dir)) return;
  for (const caseName of readdirSync(dir)) {
    const p = join(dir, caseName, "input.oui");
    if (existsSync(p)) files.push(p);
  }
}
addDir("tests/fixtures/1.0/streaming");
addDir("tests/fixtures/1.0/grammar");
addDir("tests/fixtures/1.0/evaluation");
for (const demo of ["1_hangar_director", "2_rpg_merchant", "3_charts_kitchensink", "4_ai_prompt"]) {
  const p = `demo/showcase/${demo}.oui`;
  if (existsSync(p)) files.push(p);
}

// ---------------------------------------------------------------------------
// 1) Godot dump (single headless run for all files).
// ---------------------------------------------------------------------------
const res = files.map((f) => "res://" + f);
const out = execFileSync(GODOT, ["--headless", "--path", ".", "--script", "res://tools/stream_dump.gd", "--", ...res], {
  encoding: "utf8",
  maxBuffer: 256 * 1024 * 1024,
});
const godotFacts = new Map(); // "file:prefix" -> fact
for (const line of out.split("\n")) {
  if (!line.startsWith("{")) continue;
  const f = JSON.parse(line);
  godotFacts.set(f.file + ":" + f.prefix, f);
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

let total = 0;
let mismatches = 0;
const mismatchSamples = [];

for (const file of files) {
  const text = readFileSync(file, "utf8");
  const sp = createStreamingParser(libFor(file), "Stack");
  const checkpoints = [];
  for (let pos = CHUNK; pos < text.length; pos += CHUNK) checkpoints.push(pos);
  if (!checkpoints.includes(text.length)) checkpoints.push(text.length);

  let pos = 0;
  for (const prefix of checkpoints) {
    const final = prefix >= text.length;
    let r = sp.push(text.slice(pos, prefix));
    pos = prefix;
    if (final) r = sp.getResult(true);
    const lc = normLc(r);
    const gd = godotFacts.get("res://" + file + ":" + prefix);
    total++;
    if (!gd) {
      mismatches++;
      mismatchSamples.push({ file, prefix, problem: "missing godot fact" });
      continue;
    }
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
      mismatches++;
      if (mismatchSamples.length < 24) mismatchSamples.push({ file, prefix, diffs });
    }
  }
}

console.log(`stream-equality: ${total} prefixes compared across ${files.length} programs`);
console.log(`mismatches: ${mismatches}`);
for (const m of mismatchSamples) {
  console.log("---", m.file, "prefix", m.prefix);
  for (const d of m.diffs || [m.problem]) console.log("   ", d);
}
writeFileSync("/tmp/stream_equality_result.json", JSON.stringify({ total, mismatches, files: files.length }));
process.exit(mismatches === 0 ? 0 : 1);
