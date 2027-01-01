import assert from "node:assert/strict";
import test from "node:test";

import { createReportStatusHandlers } from "../src/report_status.js";

const NOW = Date.UTC(2026, 11, 14, 10, 0, 0);
const PROJECT = "project";
const COMMITTED_AT = "2026-12-14T10:00:05.000Z";
const OFFICER = { localId: "officer-1", email: "officer@nagarsathi.com" };

function str(value) {
  return { stringValue: value };
}

function ts(millis) {
  return { timestampValue: new Date(millis).toISOString() };
}

function int(value) {
  return { integerValue: String(value) };
}

function reportFields(overrides = {}) {
  return {
    title: str("Overflowing bin"),
    status: str("reported"),
    ward: int(10),
    municipality: str("KMC"),
    reporterId: str("citizen-1"),
    createdAt: ts(Date.UTC(2026, 11, 1, 9, 0, 0)),
    photoUrls: { arrayValue: { values: [str("https://example.com/photo.jpg")] } },
    photoThumbnails: {
      arrayValue: { values: [str("https://example.com/thumb.jpg")] },
    },
    ...overrides,
  };
}

function staffFields(overrides = {}) {
  return {
    role: str("staff"),
    active: { booleanValue: true },
    assignedWard: int(10),
    municipality: str("KMC"),
    ...overrides,
  };
}

function deviceDoc(token) {
  return {
    name: `projects/${PROJECT}/databases/(default)/documents/users/citizen-1/devices/${token}`,
    fields: { uid: str("citizen-1"), token: str(token) },
  };
}

function fixture({
  report = reportFields(),
  channels = ["push", "email"],
  email = "citizen@example.com",
  ownerLookupEmail = "",
  commentDoc = null,
  devices = ["token-one"],
  progressNote = "",
  sendMailImpl = async () => ({ ok: true }),
  wireMailer = true,
  mailReply = { status: 200, body: { sent: true } },
} = {}) {
  const commits = [];
  const emails = [];
  const mailRequests = [];
  const logs = [];
  const fetchImpl = async (url, init = {}) => {
    const method = init.method || "GET";
    if (url === "https://mail.test/exec") {
      mailRequests.push(JSON.parse(init.body));
      return Response.json(mailReply.body, { status: mailReply.status });
    }
    if (url.includes("accounts:lookup")) {
      let lookup = {};
      try {
        lookup = JSON.parse(init.body || "{}");
      } catch {
        lookup = {};
      }
      if (Array.isArray(lookup.localId)) {
        return Response.json({
          users: ownerLookupEmail
            ? [{ localId: "citizen-1", email: ownerLookupEmail }]
            : [],
        });
      }
      return Response.json({ users: [{ localId: OFFICER.localId, email: OFFICER.email }] });
    }
    if (url.includes("/documents/reports/rep_1/official_comments/")) {
      if (!commentDoc) return new Response("", { status: 404 });
      return Response.json({
        name: "projects/project/databases/(default)/documents/reports/rep_1/official_comments",
        fields: commentDoc,
        updateTime: "2026-12-14T09:50:00.000Z",
      });
    }
    if (url.includes("messages:send")) {
      return Response.json({ name: "projects/project/messages/1" });
    }
    if (url.includes("documents:commit")) {
      const body = JSON.parse(init.body);
      commits.push(body);
      const writeResults = (body.writes || []).map(() => ({ updateTime: COMMITTED_AT }));
      return Response.json({ writeResults, commitTime: COMMITTED_AT });
    }
    if (url.includes("/documents/config/admins")) {
      return Response.json({ name: "x", fields: { emails: { arrayValue: { values: [] } } } });
    }
    if (url.includes("/documents/ward_officers/officer-1")) {
      return Response.json({
        name: "x",
        fields: staffFields(),
        updateTime: "2026-12-14T09:00:00.000Z",
      });
    }
    if (url.includes("/documents/reports/rep_1/timeline")) {
      return Response.json({ documents: [] });
    }
    if (url.includes("/documents/reports/rep_1")) {
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/reports/rep_1`,
        fields: report,
        updateTime: "2026-12-14T09:30:00.000Z",
      });
    }
    if (url.includes("/users/citizen-1/devices")) {
      return Response.json({ documents: devices.map(deviceDoc) });
    }
    if (url.endsWith("/documents/users/citizen-1")) {
      return Response.json({
        name: `projects/${PROJECT}/databases/(default)/documents/users/citizen-1`,
        fields: {
          uid: str("citizen-1"),
          email: str(email),
          notificationChannels: { arrayValue: { values: channels.map(str) } },
          fcmTokens: { arrayValue: { values: devices.map(str) } },
        },
        updateTime: "2026-12-14T09:00:00.000Z",
      });
    }
    return new Response("", { status: 404 });
  };

  const handlers = createReportStatusHandlers({
    projectId: () => PROJECT,
    accessToken: async () => "access-token",
    messagingAccessToken: async () => "fcm-token",
    superAdminEmails: new Set(["admin@nagarsathi.app"]),
    fetch: fetchImpl,
    now: () => NOW,
    logger: {
      error() {},
      info(...args) {
        logs.push(args);
      },
    },
    ...(wireMailer
      ? {
          sendMail: async (env, message) => {
            emails.push(message);
            return sendMailImpl(env, message);
          },
        }
      : {}),
  });

  return { handlers, commits, emails, mailRequests, logs };
}

function request(body) {
  return new Request("https://worker.test/reports/status", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: "Bearer id-token",
    },
    body: JSON.stringify(body),
  });
}

test("US-28 sends an email on ward acceptance with required content", async () => {
  const { handlers, emails } = fixture();
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  assert.equal(emails.length, 1);
  const mail = emails[0];
  assert.equal(mail.to, "citizen@example.com");
  assert.match(mail.subject, /accepted/i);
  assert.match(mail.text, /NS-MGK31S/);
  assert.match(mail.text, /https:\/\/worker\.test\/r\/rep_1/);
  assert.match(mail.text, /https:\/\/example\.com\/thumb\.jpg/);
  assert.match(mail.html, /official response/i);
  assert.match(mail.html, /unsubscribe/i);
});

test("US-28 fallback uses the OTP Gmail Apps Script request format", async () => {
  const { handlers, mailRequests } = fixture({ wireMailer: false });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    {
      GMAIL_MAIL_ENDPOINT: "https://mail.test/exec",
      GMAIL_MAIL_SECRET: "shared-key",
    },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.email.state, "sent");
  assert.equal(mailRequests.length, 1);
  assert.equal(mailRequests[0].apiKey, "shared-key");
  assert.equal(mailRequests[0].to, "citizen@example.com");
  assert.match(mailRequests[0].subject, /accepted/i);
  assert.match(mailRequests[0].text, /NS-MGK31S/);
  assert.match(mailRequests[0].html, /unsubscribe/i);
});

test("US-28 treats an Apps Script 200 error payload as a failed email", async () => {
  const { handlers } = fixture({
    wireMailer: false,
    mailReply: { status: 200, body: { error: "Unauthorized." } },
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    {
      GMAIL_MAIL_ENDPOINT: "https://mail.test/exec",
      GMAIL_MAIL_SECRET: "wrong-key",
    },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.email.state, "failed");
  assert.equal(body.email.sent, false);
  assert.equal(body.email.error, "Unauthorized.");
});

test("US-28 reports a failed email when Gmail settings are missing", async () => {
  const { handlers } = fixture({ wireMailer: false });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    {},
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.report.status, "accepted");
  assert.equal(body.email.state, "failed");
  assert.equal(body.email.sent, false);
});

test("US-28 sends emails for in progress and resolution", async () => {
  for (const status of ["in_progress", "resolved"]) {
    const { handlers, emails } = fixture({
      report: reportFields({ status: str("accepted") }),
    });
    // allow accepted -> in_progress -> resolved path by starting accepted
    const first =
      status === "resolved"
        ? "in_progress"
        : status;
    if (status === "resolved") {
      const report = reportFields({ status: str("in_progress") });
      const f = fixture({ report });
      const r = await f.handlers.updateStatus(
        request({
          reportId: "rep_1",
          status: "resolved",
          resolutionNote: "Pothole filled and road cleaned.",
          resolutionPhotos: ["https://example.com/proof.jpg"],
        }),
        { GMAIL_MAIL_SECRET: "secret" },
      );
      assert.equal(r.status, 200);
      assert.equal(f.emails.length, 1);
    } else {
      const r = await handlers.updateStatus(
        request({ reportId: "rep_1", status: first }),
        { GMAIL_MAIL_SECRET: "secret" },
      );
      assert.equal(r.status, 200);
      assert.equal(emails.length, 1);
    }
  }
});

test("US-28 sends an email when a report moves to under review", async () => {
  const { handlers, emails } = fixture({
    report: reportFields({ status: str("reported") }),
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "under_review" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.report.status, "under_review");
  assert.equal(body.email.state, "sent");
  assert.equal(body.email.sent, true);
  assert.equal(emails.length, 1);
  assert.equal(emails[0].to, "citizen@example.com");
  assert.match(emails[0].subject, /under review/i);
  assert.match(emails[0].text, /NS-MGK31S/);
});

test("US-28 skips the under review email when the citizen disabled email", async () => {
  const { handlers, emails } = fixture({
    report: reportFields({ status: str("reported") }),
    channels: ["push"],
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "under_review" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.report.status, "under_review");
  assert.equal(body.email.state, "disabled");
  assert.equal(emails.length, 0);
});

test("US-28 sends an email for every meaningful status transition", async () => {
  const transitions = [
    ["reported", "under_review"],
    ["under_review", "accepted"],
    ["reported", "accepted"],
    ["under_review", "assigned"],
    ["accepted", "assigned"],
    ["under_review", "in_progress"],
    ["accepted", "in_progress"],
    ["assigned", "resolved"],
    ["in_progress", "resolved"],
    ["reported", "rejected"],
    ["under_review", "rejected"],
  ];
  for (const [from, to] of transitions) {
    const { handlers, emails } = fixture({
      report: reportFields({ status: str(from) }),
    });
    const requestBody =
      to === "resolved"
        ? {
            reportId: "rep_1",
            status: to,
            resolutionNote: "Pothole filled and road cleaned.",
            resolutionPhotos: ["https://example.com/proof.jpg"],
          }
        : { reportId: "rep_1", status: to };
    const response = await handlers.updateStatus(request(requestBody), {
      GMAIL_MAIL_SECRET: "secret",
    });
    assert.equal(response.status, 200, `${from} -> ${to}`);
    const body = await response.json();
    assert.equal(body.report.status, to, `${from} -> ${to}`);
    assert.equal(body.email.state, "sent", `${from} -> ${to}`);
    assert.equal(body.email.sent, true, `${from} -> ${to}`);
    assert.equal(emails.length, 1, `${from} -> ${to}`);
    assert.equal(emails[0].to, "citizen@example.com", `${from} -> ${to}`);
    assert.match(emails[0].subject, /NS-MGK31S/, `${from} -> ${to}`);
  }
});

test("US-28 skips the assigned email when the citizen disabled email", async () => {
  const { handlers, emails } = fixture({
    report: reportFields({ status: str("accepted") }),
    channels: ["push"],
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "assigned" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.email.state, "disabled");
  assert.equal(emails.length, 0);
});

test("US-28 skips the rejected email when the citizen disabled email", async () => {
  const { handlers, emails } = fixture({
    report: reportFields({ status: str("reported") }),
    channels: ["push"],
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "rejected" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.email.state, "disabled");
  assert.equal(emails.length, 0);
});

test("US-28 handles a missing recipient safely", async () => {
  const { handlers, emails } = fixture({
    report: reportFields({ status: str("reported") }),
    email: "",
    ownerLookupEmail: "",
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "under_review" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.report.status, "under_review");
  assert.equal(body.email.state, "no-recipient");
  assert.equal(body.email.sent, false);
  assert.equal(emails.length, 0);
});

test("US-28 falls back to the Firebase Auth email when the profile has none", async () => {
  const { handlers, emails } = fixture({
    report: reportFields({ status: str("reported") }),
    email: "",
    ownerLookupEmail: "citizen@example.com",
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "under_review" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.email.state, "sent");
  assert.equal(emails.length, 1);
  assert.equal(emails[0].to, "citizen@example.com");
});

test("US-28 sends an email for an official comment", async () => {
  const { handlers, emails } = fixture();
  const response = await handlers.addComment(
    new Request("https://worker.test/reports/comments", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer id-token",
      },
      body: JSON.stringify({
        reportId: "rep_1",
        commentId: "comment_abc123",
        text: "Our team checked the bin and scheduled a pickup tomorrow morning.",
      }),
    }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.email.state, "sent");
  assert.equal(body.email.sent, true);
  assert.equal(emails.length, 1);
  assert.equal(emails[0].to, "citizen@example.com");
  assert.match(emails[0].subject, /NS-MGK31S/);
  assert.match(emails[0].subject, /comment/i);
  assert.match(emails[0].text, /pickup tomorrow morning/);
  assert.match(emails[0].html, /unsubscribe/i);
});

test("US-28 skips the comment email when the citizen disabled email", async () => {
  const { handlers, emails } = fixture({ channels: ["push"] });
  const response = await handlers.addComment(
    new Request("https://worker.test/reports/comments", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer id-token",
      },
      body: JSON.stringify({
        reportId: "rep_1",
        commentId: "comment_abc123",
        text: "Our team checked the bin.",
      }),
    }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.email.state, "disabled");
  assert.equal(emails.length, 0);
});

test("US-28 comment email reports an Apps Script 200 error as failed", async () => {
  const { handlers, emails } = fixture({
    wireMailer: false,
    mailReply: { status: 200, body: { error: "Unauthorized." } },
  });
  const response = await handlers.addComment(
    new Request("https://worker.test/reports/comments", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer id-token",
      },
      body: JSON.stringify({
        reportId: "rep_1",
        commentId: "comment_abc123",
        text: "Our team checked the bin.",
      }),
    }),
    {
      GMAIL_MAIL_ENDPOINT: "https://mail.test/exec",
      GMAIL_MAIL_SECRET: "wrong-key",
    },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.email.state, "failed");
  assert.equal(body.email.sent, false);
  assert.equal(body.email.error, "Unauthorized.");
  assert.equal(emails.length, 0);
});

test("US-28 a duplicate comment sends no second email", async () => {
  const { handlers, emails } = fixture({
    commentDoc: {
      reportId: str("rep_1"),
      authorUid: str("officer-1"),
      authorName: str("Ward Officer"),
      text: str("Our team checked the bin."),
      createdAt: ts(NOW - 60000),
    },
  });
  const response = await handlers.addComment(
    new Request("https://worker.test/reports/comments", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer id-token",
      },
      body: JSON.stringify({
        reportId: "rep_1",
        commentId: "comment_abc123",
        text: "Our team checked the bin.",
      }),
    }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.notification.state, "unchanged");
  assert.equal(body.email.state, "unchanged");
  assert.equal(emails.length, 0);
});

test("US-28 email failure does not block status update", async () => {
  const { handlers, emails } = fixture({
    sendMailImpl: async () => ({ ok: false, error: "boom" }),
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.report.status, "accepted");
  assert.equal(body.email.state, "failed");
  assert.equal(emails.length, 1);
});

test("US-28 does not send email when the status is already current", async () => {
  const { handlers, emails } = fixture({
    report: reportFields({ status: str("accepted") }),
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.notification.state, "unchanged");
  assert.equal(emails.length, 0);
});

test("US-28 skips email when citizen disabled it", async () => {
  const { handlers, emails } = fixture({ channels: ["push"] });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  assert.equal(emails.length, 0);
  const body = await response.json();
  assert.equal(body.email.state, "disabled");
});

function diagnosticLog(logs) {
  const entry = logs.find((args) => args[0] === "Status email diagnostic");
  assert.ok(entry, "expected a status email diagnostic log");
  return entry[1];
}

function assertNoSensitiveData(logs) {
  const text = JSON.stringify(logs);
  for (const value of [
    "citizen@example.com",
    "rep_1",
    "citizen-1",
    "access-token",
    "fcm-token",
    "secret",
    "shared-key",
    "id-token",
    "NS-MGK31S",
    "Overflowing bin",
    "Unauthorized.",
  ]) {
    assert.equal(text.includes(value), false, `log leaked ${value}`);
  }
}

test("US-28 diagnostic log records a sent status email without sensitive data", async () => {
  const { handlers, logs } = fixture({
    report: reportFields({ status: str("accepted") }),
    sendMailImpl: async () => ({ ok: true, httpStatus: 200, sent: true }),
  });
  const response = await handlers.updateStatus(
    request({ reportId: "rep_1", status: "in_progress" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  assert.deepEqual(diagnosticLog(logs), {
    transition: "accepted->in_progress",
    emailBranch: true,
    recipientFound: true,
    gmailAttempted: true,
    appsScriptStatus: 200,
    appsScriptSent: true,
    emailState: "sent",
    reason: null,
  });
  assertNoSensitiveData(logs);
});

test("US-28 diagnostic log records sanitized failure reasons", async () => {
  const disabled = fixture({ channels: ["push"] });
  await disabled.handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(diagnosticLog(disabled.logs).emailBranch, true);
  assert.equal(diagnosticLog(disabled.logs).recipientFound, false);
  assert.equal(diagnosticLog(disabled.logs).emailState, "disabled");
  assert.equal(diagnosticLog(disabled.logs).reason, "disabled");
  assertNoSensitiveData(disabled.logs);

  const missing = fixture({ email: "" });
  await missing.handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(diagnosticLog(missing.logs).recipientFound, false);
  assert.equal(diagnosticLog(missing.logs).emailState, "no-recipient");
  assert.equal(diagnosticLog(missing.logs).reason, "no-recipient");
  assertNoSensitiveData(missing.logs);

  const rejected = fixture({
    wireMailer: false,
    mailReply: { status: 200, body: { error: "Unauthorized." } },
  });
  const response = await rejected.handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    {
      GMAIL_MAIL_ENDPOINT: "https://mail.test/exec",
      GMAIL_MAIL_SECRET: "shared-key",
    },
  );
  assert.equal(response.status, 200);
  assert.deepEqual(diagnosticLog(rejected.logs), {
    transition: "reported->accepted",
    emailBranch: true,
    recipientFound: true,
    gmailAttempted: true,
    appsScriptStatus: 200,
    appsScriptSent: false,
    emailState: "failed",
    reason: "endpoint-rejected",
  });
  assertNoSensitiveData(rejected.logs);
});

test("US-28 diagnostic log covers unchanged and invalid transitions", async () => {
  const { handlers, logs } = fixture({
    report: reportFields({ status: str("accepted") }),
  });
  await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(diagnosticLog(logs).emailBranch, false);
  assert.equal(diagnosticLog(logs).reason, "unchanged");
  assertNoSensitiveData(logs);
});

test("US-28 unsubscribe link removes email preference", async () => {
  const { handlers, emails } = fixture();
  await handlers.updateStatus(
    request({ reportId: "rep_1", status: "accepted" }),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(emails.length, 1);
  const match = emails[0].html.match(/token=([^"&]+)/);
  assert.ok(match);
  const token = decodeURIComponent(match[1]);
  const response = await handlers.emailPreferences(
    new Request(`https://worker.test/email-preferences?token=${encodeURIComponent(token)}`),
    { GMAIL_MAIL_SECRET: "secret" },
  );
  assert.equal(response.status, 200);
  const text = await response.text();
  assert.match(text, /updated/i);
});
