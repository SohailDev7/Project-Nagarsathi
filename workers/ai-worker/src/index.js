import {
  createIssueClassifyHandlers,
  readBearerToken,
} from "../../central-worker/src/ai_classify.js";
import { verifyFirebaseIdToken } from "./firebase_auth.js";

/// The classifier itself is the same tested module the central worker imports,
/// so there is one implementation and this worker only adds the entry point.

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "Content-Type, Authorization",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
    },
  });
}

const classifier = createIssueClassifyHandlers({
  callerFor: async (request, env) => {
    const idToken = String(readBearerToken(request) || "").trim();
    if (!idToken) {
      return { response: json({ error: "Sign in to scan a photo." }, 401) };
    }
    const verified = await verifyFirebaseIdToken(env, idToken);
    if (verified.error) {
      return { response: json({ error: verified.error }, verified.status || 401) };
    }
    return { uid: verified.uid };
  },
  logger: console,
});

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") return json({ ok: true });

    // Says which provider keys the deployment actually has, without values:
    // the one question worth answering when a scan comes back empty.
    if (url.pathname === "/health") {
      return json({
        ok: true,
        providers: [
          env.GEMINI_API_KEY ? "gemini" : null,
          env.GROQ_API_KEY ? "groq" : null,
        ].filter(Boolean),
      });
    }

    if (url.pathname === "/ai/classify-issue") {
      if (request.method !== "POST") {
        return json({ error: "Use POST." }, 405);
      }
      return classifier.classifyIssue(request, env);
    }

    if (url.pathname === "/ai/summarize-report") {
      if (request.method !== "POST") {
        return json({ error: "Use POST." }, 405);
      }
      return classifier.summarizeReport(request, env);
    }

    if (url.pathname === "/ai/feedback") {
      if (request.method !== "POST") {
        return json({ error: "Use POST." }, 405);
      }
      return classifier.recordFeedback(request, env);
    }

    return json({ error: "Not found." }, 404);
  },
};
