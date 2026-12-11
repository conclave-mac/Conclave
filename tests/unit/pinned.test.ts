// "Fissa in alto": colonna `pinned` additiva su un DB esistente e ordine della cronologia (db.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";

// DB di una versione senza `pinned` (solo le colonne originali), creato prima di caricare db.ts.
const dir = mkdtempSync(join(tmpdir(), "council-unit-pinned-"));
mkdirSync(join(dir, "data"));
process.env.COUNCIL_DATA = dir;
const old = new DatabaseSync(join(dir, "data", "council.db"));
old.exec(`CREATE TABLE debates (id INTEGER PRIMARY KEY AUTOINCREMENT, question TEXT NOT NULL, models TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'running', verdict TEXT, created_at TEXT NOT NULL DEFAULT (datetime('now')));
  INSERT INTO debates (question, models, status, created_at) VALUES ('vecchia 1', '[]', 'done', '2026-01-01 10:00:00'),
  ('vecchia 2', '[]', 'done', '2026-01-02 10:00:00');`);
old.close();
const db = await import("../../src/db.ts");
test.after(() => rmSync(dir, { recursive: true, force: true }));

type Row = { id: number; question: string; pinned: number };
const list = (q?: string) => db.listDebates(50, q) as unknown as Row[];

test("DB esistente: la colonna nasce da sola e le righe vecchie non sono fissate", () => {
  const rows = list();
  assert.equal(rows.length, 2);
  assert.ok(rows.every((r) => r.pinned === 0), "pinned è 0 (mai null) per le righe vecchie");
  assert.deepEqual(rows.map((r) => r.question), ["vecchia 2", "vecchia 1"]);
});

test("fissata in cima, anche con una discussione più recente; sgancio la rimette al suo posto", () => {
  const opts = { rounds: 0, judge: "a", claudeModel: "sonnet" };
  const fresh = db.createDebate("nuova", ["a"], opts);
  const oldest = list().find((r) => r.question === "vecchia 1")!;
  assert.equal(db.pinDebate(oldest.id, true), true);
  assert.deepEqual(list().map((r) => r.question), ["vecchia 1", "nuova", "vecchia 2"]);
  assert.equal(list().find((r) => r.id === oldest.id)!.pinned, 1);
  // Anche nei risultati di ricerca.
  assert.equal(list("vecchia")[0].question, "vecchia 1");
  assert.equal(db.pinDebate(oldest.id, false), true);
  assert.deepEqual(list().map((r) => r.question), ["nuova", "vecchia 2", "vecchia 1"]);
  assert.equal(db.pinDebate(fresh + 999, true), false, "id sconosciuto");
});

test("fissare non cambia updated_at né il titolo", () => {
  const r = list()[0];
  const before = db.getDebate(r.id) as unknown as { updated_at: string; title: string | null };
  db.pinDebate(r.id, true);
  const after = db.getDebate(r.id) as unknown as { updated_at: string; title: string | null };
  assert.equal(after.updated_at, before.updated_at);
  assert.equal(after.title, before.title);
});
