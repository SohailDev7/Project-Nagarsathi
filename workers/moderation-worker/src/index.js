// Entry point for the moderation AI worker.
//
// Firestore writes, the Firebase service account, Gmail warning emails and the
// admin checks live in the central worker
// (`workers/central-worker/src/moderation.js`).
// This worker only asks Gemini (or Groq as fallback) for duplicate suggestions
// and checks profile photos, so it needs just GEMINI_API_KEY and/or
// GROQ_API_KEY as secrets.

import {
  createAvatarCheckHandler,
  createDuplicateSuggestionHandler,
  geminiApiKeys,
  json,
} from "./ai.js";

const suggestDuplicates = createDuplicateSuggestionHandler({ logger: console });
const checkAvatar = createAvatarCheckHandler({ logger: console });

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === "OPTIONS") return json({ ok: true });

    if (request.method === "GET" && url.pathname === "/health") {
      return json({
        ok: true,
        providers: [
          geminiApiKeys(env).length > 0 ? "gemini" : null,
          env.GROQ_API_KEY ? "groq" : null,
        ].filter(Boolean),
        geminiKeys: geminiApiKeys(env).length,
      });
    }

    if (request.method !== "POST") return json({ error: "Use POST." }, 405);

    if (url.pathname === "/duplicate-candidates") {
      return suggestDuplicates(request, env);
    }
    if (url.pathname === "/avatar-check") {
      return checkAvatar(request, env);
    }
    return json({ error: "Not found." }, 404);
  },
};
