// Lettere stabili nei turni di una discussione (assignLetters, priorLetters).
import { test } from "node:test";
import assert from "node:assert/strict";
import { assignLetters, priorLetters, LETTERS } from "../../src/debate/prompts.ts";

const same = <T>(a: T[]) => [...a];
const reverse = <T>(a: T[]) => [...a].reverse();
const meta = (turn: number, list: { id: string; letter: string }[]) => ({ turn, content: JSON.stringify(list) });

test("primo turno: lettere fra le prime n, in ordine casuale", () => {
  assert.deepEqual(assignLetters(["x", "y", "z"], undefined, same), ["A", "B", "C"]);
  assert.deepEqual(assignLetters(["x", "y", "z"], undefined, reverse), ["C", "B", "A"]);
});

test("turno ≥ 1: chi c'era tiene la sua lettera, i nuovi ne prendono una mai usata", () => {
  const prior = priorLetters([meta(0, [{ id: "g", letter: "B" }, { id: "q", letter: "A" }, { id: "n", letter: "C" }])]);
  // n esce, m entra: m non può prendere C (citata nel verdetto precedente per n).
  assert.deepEqual(assignLetters(["q", "g", "m"], prior, same), ["A", "B", "D"]);
});

test("lettere di voci assenti solo quando quelle libere finiscono", () => {
  const used = LETTERS.split("").slice(0, 10).map((l, i) => ({ id: "v" + i, letter: l }));
  const prior = priorLetters([meta(0, used)]);
  const got = assignLetters(["v0", "n1", "n2", "n3"], prior, same);
  assert.equal(got[0], "A");
  assert.deepEqual(got.slice(1, 3), ["K", "L"]);
  assert.ok(got[3] !== "A" && !["K", "L"].includes(got[3]) && LETTERS.includes(got[3]));
  assert.equal(new Set(got).size, got.length);
});

test("priorLetters: vince la lettera del turno 0, poi la più recente; valori rovinati ignorati", () => {
  const p = priorLetters([
    meta(2, [{ id: "g", letter: "C" }, { id: "m", letter: "E" }]),
    meta(0, [{ id: "g", letter: "A" }]),
    meta(1, [{ id: "m", letter: "D" }, { id: "x", letter: "Z" }]),
    { turn: 3, content: "{rotto" },
  ]);
  assert.deepEqual(p.byId, { g: "A", m: "E" });
  assert.deepEqual(p.used, ["A", "C", "D", "E"]);
});

test("una lettera già presa da un'altra voce non si duplica", () => {
  // Turni vecchi rimescolati: g e m hanno avuto entrambe la B in turni diversi.
  const prior = { byId: { g: "B", m: "B" }, used: ["A", "B"] };
  const got = assignLetters(["g", "m"], prior, same);
  assert.equal(got[0], "B");
  assert.equal(got[1], "C");
});
