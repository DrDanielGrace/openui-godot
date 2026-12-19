import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { createStreamingParser } from "@openuidev/lang-core";

const read = name => JSON.parse(readFileSync(name, "utf8"));
function normalize({ root, meta }) {
  const tree = [];
  function visit(value) {
    if (Array.isArray(value)) return value.forEach(visit);
    if (value?.type !== "element") return;
    tree.push(value.typeName);
    Object.values(value.props ?? {}).forEach(visit);
  }
  visit(root);
  return {
    stmts: meta.statementCount, incomplete: !!meta.incomplete, unresolved: [...meta.unresolved].sort(),
    orphaned: [...meta.orphaned].sort(), errors: meta.errors.map(e => String(e.code)).sort(),
    has_root: root != null, tree,
  };
}

export function wordCapture() {
  const source = read(".streamscope/trace-1.json");
  const plan = source.trace.map(({ file, chunks: chars }) => {
    const chunks = [];
    let start = 0;
    for (let i = 0; i < chars.length; i++) {
      if (i + 1 === chars.length || (/\w/.test(chars[i]) && !/\w/.test(chars[i+1]))) {
        chunks.push(chars.slice(start, i + 1).join(""));
        start = i + 1;
      }
    }
    return { file, chunks };
  });
  writeFileSync(".streamscope/word-plan.json", JSON.stringify(plan));
  const dump = execFileSync(process.env.GODOT || (process.platform === "win32" ? "godot" : "./run-demo.sh"),
    ["--headless", "--path", ".", "--script", "res://tools/word_dump.gd"],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024, timeout: 90000 });
  assert(dump.includes("DUMP_DONE"));
  const rows = dump.split("\n").filter(s => s.startsWith("{")).map(s => JSON.parse(s));
  const pushed = { total: 0, matched: 0 }, completed = { total: 0, matched: 0 };
  let cursor = 0;
  const trace = plan.map(({ file, chunks }) => {
    const lib = file.startsWith("demo/") ? "addons/openui/spec/standard_library.json" : "tests/fixtures/1.0/library.json";
    const parser = createStreamingParser(read(lib).schema, "Stack");
    let prefix = 0;
    const checkpoints = [];
    function record(result, final) {
      const row = rows[cursor++];
      assert(row.file === `res://${file}` && row.prefix === prefix && row.final === final);
      const reference = normalize(result);
      const godot = Object.fromEntries(Object.keys(reference).map(k => [k, row[k]]));
      const tally = final ? completed : pushed;
      tally.total++;
      if (JSON.stringify(reference) === JSON.stringify(godot)) tally.matched++;
      checkpoints.push({ prefix, final, reference, godot, publishedRoot: row.published_root });
    }
    for (const chunk of chunks) {
      prefix += Array.from(chunk).length;
      record(parser.push(chunk), false);
    }
    record(parser.getResult(true), true);
    return { file, chunks, checkpoints };
  });
  assert.equal(rows.length, cursor);
  console.log("word ends", pushed, completed);
  writeFileSync(".streamscope/trace-word.json", JSON.stringify({ width: "word", pushed, completed, trace }));
}
