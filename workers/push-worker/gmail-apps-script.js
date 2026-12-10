/**
 * Google Apps Script mail endpoint for report notifications.
 *
 * 1. Open https://script.google.com and click New project.
 * 2. Replace Code.gs with this file.
 * 3. Project settings -> Script properties -> Add property:
 *      MAIL_API_KEY = <the key you set as GMAIL_MAIL_SECRET in the worker>
 * 4. Deploy -> New deployment -> Web app.
 *    Execute as: Me   |   Who has access: Anyone
 * 5. Copy the /exec URL. That is GMAIL_MAIL_ENDPOINT.
 */

function doPost(event) {
  const output = (body) =>
    ContentService.createTextOutput(JSON.stringify(body)).setMimeType(
      ContentService.MimeType.JSON
    );

  try {
    const expectedKey =
      PropertiesService.getScriptProperties().getProperty("MAIL_API_KEY");
    const payload = JSON.parse(event.postData.contents);
    const suppliedKey = String(payload.apiKey || "");
    if (!expectedKey || suppliedKey !== expectedKey) {
      return output({ error: "Unauthorized." });
    }

    const to = String(payload.to || "").trim();
    const subject = String(payload.subject || "").trim();
    const text = String(payload.text || "").trim();
    const html = String(payload.html || "").trim();

    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(to)) {
      return output({ error: "Invalid recipient." });
    }
    if (!subject || (!text && !html)) {
      return output({ error: "Missing email content." });
    }

    GmailApp.sendEmail(to, subject, text, {
      htmlBody: html || undefined,
      name: "NagarSathi",
    });

    return output({ sent: true });
  } catch (error) {
    return output({ error: String(error) });
  }
}
