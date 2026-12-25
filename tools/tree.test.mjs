// Run: node --test tools/tree.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
const T = createRequire(import.meta.url)("../tree.js");

const u = (content, extra) => ({ role: "user", content, ...extra });
const a = (content, extra) => ({ role: "assistant", content, ...extra });
const ids = (turns) => turns.map((t) => t.id);

test("an old chat reads as one straight line", () => {
  const t = T.build([u("What is a derivative?"), a("A rate of change."), u("Example?"), a("x² has 2x.")]);
  assert.deepEqual(ids(t.turns), ["L0", "L1", "L2", "L3"]);
  assert.deepEqual(t.turns.map((x) => x.parent), [null, "L0", "L1", "L2"]);
  assert.deepEqual(t.kids(null).map((n) => n.id), ["L0"]);
  assert.deepEqual(t.kids("L0").map((n) => n.id), ["L2"]);
  assert.deepEqual(ids(t.pathTurns("L2")), ["L0", "L1", "L2", "L3"]);
  assert.equal(t.size(null), 2);
});

test("a branch hangs off an old answer, and a path leaves its siblings out", () => {
  const t = T.build([u("Q1"), a("A1"), u("Q2"), a("A2"),
    u("Why?", { id: "t1", parent: "L1" }), a("Because.", { id: "t2", parent: "t1" }),
    u("Deeper", { id: "t3", parent: "t2" }), a("Deeper answer", { id: "t4", parent: "t3" })]);
  assert.deepEqual(t.kids("L0").map((n) => n.id), ["L2", "t1"]);
  assert.deepEqual(ids(t.pathTurns("t3")), ["L0", "L1", "t1", "t2", "t3", "t4"]);
  assert.ok(!t.pathTurns("t3").some((x) => x.content === "Q2"));
  assert.deepEqual(ids(t.pathTurns("L2")), ["L0", "L1", "L2", "L3"]);
  assert.equal(t.size("L0"), 4);
});

test("questions asked from the root are siblings", () => {
  const t = T.build([u("Q", { id: "x", parent: null }), a("A", { id: "y", parent: "x" }), u("R", { id: "z", parent: null })]);
  assert.deepEqual(t.kids(null).map((n) => n.id), ["x", "z"]);
  assert.deepEqual(ids(t.pathTurns("z")), ["z"]);
  assert.deepEqual(t.pathTurns(null), []);
});

test("an old turn appended later does not shift earlier ids", () => {
  const before = T.build([u("Q1"), a("A1"), u("B", { id: "t1", parent: "L1" })]);
  const after = T.build([u("Q1"), a("A1"), u("B", { id: "t1", parent: "L1" }), u("Q2"), a("A2")]);
  assert.deepEqual(ids(before.turns).slice(0, 3), ids(after.turns).slice(0, 3));
  assert.equal(after.get("L2").q.content, "Q2");
  assert.equal(after.get("L2").parent, "t1");   // the old page asked after the last stored turn
});

test("old turns split across two chunks read in merged order", () => {
  // mergeTurns sorts by `at`; the reading rule follows whatever order it is given
  const merged = [u("Q1", { at: 1 }), a("A1", { at: 2 }), u("Q2", { at: 3 }), a("A2", { at: 4 })];
  const t = T.build(merged);
  assert.deepEqual(ids(t.pathTurns("L2")), ["L0", "L1", "L2", "L3"]);
});

test("a quote stays on the question and is added only when sent", () => {
  const t = T.build([u("Q"), a("A"), u("Why this?", { id: "t1", parent: "L1", quote: "this step" })]);
  assert.equal(t.get("t1").q.quote, "this step");
  assert.equal(t.get("t1").q.content, "Why this?");
  assert.match(T.withQuote("Why this?", "this step"), /^About this passage of your answer: "this step"\n\nWhy this\?$/);
  assert.equal(T.withQuote("Plain", null), "Plain");
});

test("an unanswered question is a node with no answer", () => {
  const t = T.build([u("Q"), a("A"), u("Pending", { id: "t1", parent: "L1" })]);
  assert.equal(t.get("t1").a, null);
  assert.deepEqual(ids(t.pathTurns("t1")), ["L0", "L1", "t1"]);
  // a retry asks from the question's parent with the same question; the parent's path does not hold it
  assert.deepEqual(ids(t.pathTurns(t.get("t1").parent)), ["L0", "L1"]);
});

test("consecutive old user turns (an unanswered question, then another) nest and keep their path", () => {
  const t = T.build([u("Q1"), a("A1"), u("No answer"), u("Next"), a("A3")]);
  assert.equal(t.get("L3").parent, "L2");
  assert.deepEqual(ids(t.pathTurns("L3")), ["L0", "L1", "L2", "L3", "L4"]);
});

test("an answer with no question of its own is still shown", () => {
  const t = T.build([u("Q"), a("A1"), a("A2")]);
  const n = t.get("L2");
  assert.equal(n.q, null);
  assert.equal(n.a.content, "A2");
  assert.equal(n.parent, "L0");
});

test("a broken or cyclic parent chain stops at the root", () => {
  const t = T.build([u("Q", { id: "x", parent: "gone" }), u("C1", { id: "p", parent: "q" }), u("C2", { id: "q", parent: "p" })]);
  assert.equal(t.get("x").parent, null);
  assert.ok(t.path("p").length <= 2);
});

test("readTurns does not change the stored turns", () => {
  const stored = [u("Q1"), a("A1")];
  const copy = JSON.stringify(stored);
  T.build(stored);
  assert.equal(JSON.stringify(stored), copy);
});
