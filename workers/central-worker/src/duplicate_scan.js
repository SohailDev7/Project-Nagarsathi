// Batch duplicate scan for report moderation.
//
// One-by-one "Find duplicates" is slow when there are thousands of reports, so
// the moderation screen can scan every report in small batches. The central
// worker pages through Firestore, keeps a compact index of active reports in
// D1, and uses a cheap text pre-filter to pick likely pairs. Only likely pairs
// are sent to the moderation worker (Gemini / Groq) for a final check. Confident
// pairs are stored in D1 and shown as a review list on the moderation screen.

export const SCAN_PAGE_SIZE = 25;
export const SCAN_MAX_AI_CHECKS_PER_STEP = 3;
export const SCAN_CANDIDATE_POOL = 400;
export const SCAN_MAX_CANDIDATES = 30;
export const PREFILTER_THRESHOLD = 0.34;
export const SCAN_OPEN_PAIRS_LIMIT = 100;

const STOP_WORDS = new Set([
  "the", "and", "for", "with", "this", "that", "near", "from", "have", "has",
  "are", "was", "were", "not", "but", "you", "your", "our", "there", "here",
  "very", "too", "into", "onto", "about", "after", "before", "please", "kindly",
  "को", "मा", "र", "छ", "छन्", "हो", "यो", "त्यो", "गर्न", "भएको", "पनि", "लागि",
  "बाट", "साथ", "नजिक", "अगाडि", "पछाडि", "एक", "केही", "धेरै",
]);

/// Lowercase, keep letters (any script) and numbers, collapse spaces.
export function normalizeScanText(value) {
  return String(value || "")
    .toLowerCase()
    .normalize("NFKC")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function bigramSet(text) {
  const compact = text.replace(/\s+/g, " ").trim();
  const set = new Set();
  for (let index = 0; index < compact.length - 1; index += 1) {
    set.add(compact.slice(index, index + 2));
  }
  return set;
}

function wordSet(text) {
  const set = new Set();
  for (const word of text.split(" ")) {
    if (word.length < 2 || STOP_WORDS.has(word)) continue;
    set.add(word);
  }
  return set;
}

/// Cheap 0..1 text overlap score. Uses character bigrams (works for Nepali and
/// English, and tolerates small spelling changes) and word overlap.
export function textSimilarity(left, right) {
  const a = normalizeScanText(left);
  const b = normalizeScanText(right);
  if (!a || !b) return 0;
  if (a === b) return 1;

  const aGrams = bigramSet(a);
  const bGrams = bigramSet(b);
  let sharedGrams = 0;
  for (const gram of aGrams) {
    if (bGrams.has(gram)) sharedGrams += 1;
  }
  const dice =
    aGrams.size + bGrams.size === 0
      ? 0
      : (2 * sharedGrams) / (aGrams.size + bGrams.size);

  const aWords = wordSet(a);
  const bWords = wordSet(b);
  if (aWords.size === 0 || bWords.size === 0) return dice;
  let sharedWords = 0;
  for (const word of aWords) {
    if (bWords.has(word)) sharedWords += 1;
  }
  const union = aWords.size + bWords.size - sharedWords;
  const jaccard = union === 0 ? 0 : sharedWords / union;

  return Math.max(dice, jaccard);
}

/// D1 storage for the batch duplicate scan. Tables are created on first use so
/// a database that predates this feature keeps working.
export function createDuplicateScanStore(db) {
  let schemaReady = false;

  async function ensureSchema() {
    if (schemaReady) return;
    const statements = [
      db.prepare(
        `CREATE TABLE IF NOT EXISTS duplicate_scan_state (
          id INTEGER PRIMARY KEY,
          status TEXT NOT NULL,
          cursor TEXT NOT NULL DEFAULT '',
          page_done INTEGER NOT NULL DEFAULT 0,
          pending TEXT NOT NULL DEFAULT '[]',
          scanned INTEGER NOT NULL DEFAULT 0,
          pairs_found INTEGER NOT NULL DEFAULT 0,
          ai_checks INTEGER NOT NULL DEFAULT 0,
          provider TEXT,
          error TEXT,
          started_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        )`,
      ),
      db.prepare(
        `CREATE TABLE IF NOT EXISTS duplicate_scan_items (
          id TEXT PRIMARY KEY,
          code TEXT,
          category TEXT,
          ward INTEGER,
          place TEXT,
          description TEXT,
          created_at TEXT
        )`,
      ),
      db.prepare(
        `CREATE TABLE IF NOT EXISTS duplicate_scan_pairs (
          pair_id TEXT PRIMARY KEY,
          id_a TEXT NOT NULL,
          code_a TEXT,
          desc_a TEXT,
          ward_a INTEGER,
          created_a TEXT,
          id_b TEXT NOT NULL,
          code_b TEXT,
          desc_b TEXT,
          ward_b INTEGER,
          created_b TEXT,
          category TEXT,
          confidence REAL NOT NULL,
          reason TEXT,
          status TEXT NOT NULL DEFAULT 'open',
          created_at INTEGER NOT NULL
        )`,
      ),
      db.prepare(
        `CREATE INDEX IF NOT EXISTS idx_duplicate_scan_items_category
         ON duplicate_scan_items(category, ward)`,
      ),
      db.prepare(
        `CREATE INDEX IF NOT EXISTS idx_duplicate_scan_pairs_status
         ON duplicate_scan_pairs(status, confidence)`,
      ),
    ];
    if (typeof db.batch === "function") {
      await db.batch(statements);
    } else {
      for (const statement of statements) await statement.run();
    }
    schemaReady = true;
  }

  return {
    async reset(at) {
      await ensureSchema();
      await db.prepare("DELETE FROM duplicate_scan_items").run();
      await db.prepare("DELETE FROM duplicate_scan_pairs").run();
      await db
        .prepare(
          `INSERT OR REPLACE INTO duplicate_scan_state (
            id, status, cursor, page_done, pending, scanned, pairs_found,
            ai_checks, provider, error, started_at, updated_at
          ) VALUES (1, 'running', '', 0, '[]', 0, 0, 0, NULL, NULL, ?, ?)`,
        )
        .bind(at, at)
        .run();
    },

    async getState() {
      await ensureSchema();
      const row = await db
        .prepare("SELECT * FROM duplicate_scan_state WHERE id = 1")
        .first();
      return row || null;
    },

    async saveState(state) {
      await ensureSchema();
      await db
        .prepare(
          `UPDATE duplicate_scan_state SET
            status = ?, cursor = ?, page_done = ?, pending = ?, scanned = ?,
            pairs_found = ?, ai_checks = ?, provider = ?, error = ?,
            updated_at = ?
           WHERE id = 1`,
        )
        .bind(
          state.status,
          state.cursor,
          state.page_done,
          state.pending,
          state.scanned,
          state.pairs_found,
          state.ai_checks,
          state.provider,
          state.error,
          state.updated_at,
        )
        .run();
    },

    async addItem(item) {
      await ensureSchema();
      await db
        .prepare(
          `INSERT OR REPLACE INTO duplicate_scan_items (
            id, code, category, ward, place, description, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?)`,
        )
        .bind(
          item.id,
          item.code,
          item.category,
          item.ward,
          item.place,
          item.description,
          item.createdAt,
        )
        .run();
    },

    async candidateItems({ category, ward, excludeId, limit }) {
      await ensureSchema();
      const max = Math.max(1, Math.trunc(Number(limit) || SCAN_CANDIDATE_POOL));
      if (ward !== null && ward !== undefined) {
        const result = await db
          .prepare(
            `SELECT * FROM duplicate_scan_items
             WHERE category = ? AND id != ? AND (ward = ? OR ward IS NULL)
             ORDER BY created_at DESC LIMIT ?`,
          )
          .bind(category, excludeId, ward, max)
          .all();
        return Array.isArray(result?.results) ? result.results : [];
      }
      const result = await db
        .prepare(
          `SELECT * FROM duplicate_scan_items
           WHERE category = ? AND id != ?
           ORDER BY created_at DESC LIMIT ?`,
        )
        .bind(category, excludeId, max)
        .all();
      return Array.isArray(result?.results) ? result.results : [];
    },

    async insertPair(pair) {
      await ensureSchema();
      const result = await db
        .prepare(
          `INSERT OR IGNORE INTO duplicate_scan_pairs (
            pair_id, id_a, code_a, desc_a, ward_a, created_a,
            id_b, code_b, desc_b, ward_b, created_b,
            category, confidence, reason, status, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'open', ?)`,
        )
        .bind(
          pair.pairId,
          pair.idA,
          pair.codeA,
          pair.descA,
          pair.wardA,
          pair.createdA,
          pair.idB,
          pair.codeB,
          pair.descB,
          pair.wardB,
          pair.createdB,
          pair.category,
          pair.confidence,
          pair.reason,
          pair.createdAt,
        )
        .run();
      return Number(result?.meta?.changes ?? 0) > 0;
    },

    async listPairs(status = "open", limit = SCAN_OPEN_PAIRS_LIMIT) {
      await ensureSchema();
      const max = Math.max(1, Math.trunc(Number(limit) || SCAN_OPEN_PAIRS_LIMIT));
      const result = await db
        .prepare(
          `SELECT * FROM duplicate_scan_pairs
           WHERE status = ?
           ORDER BY confidence DESC, created_at DESC LIMIT ?`,
        )
        .bind(status, max)
        .all();
      return Array.isArray(result?.results) ? result.results : [];
    },

    async countPairs(status = "open") {
      await ensureSchema();
      const row = await db
        .prepare(
          "SELECT COUNT(*) AS total FROM duplicate_scan_pairs WHERE status = ?",
        )
        .bind(status)
        .first();
      return Number(row?.total) || 0;
    },

    async resolvePair(pairId, outcome) {
      await ensureSchema();
      await db
        .prepare("UPDATE duplicate_scan_pairs SET status = ? WHERE pair_id = ?")
        .bind(outcome, pairId)
        .run();
    },
  };
}
