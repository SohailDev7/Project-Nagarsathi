# nagarsathi-transcribe

Tiny Cloudflare Worker that turns a report voice note into text.

Two engines, picked by which secret exists:

| Engine | When | Nepali | Cost |
| --- | --- | --- | --- |
| **Sarvam Saaras v4** | `SARVAM_API_KEY` secret set | Trained on Nepali and Nepali-English code-mixing | ₹100 free credits on signup (~200 min), then ₹0.49/min |
| **Workers AI Whisper** | no secret | Weak — Whisper scores ~96% WER on real Nepali calls | Free: 10,000 Neurons/day (~200 min) |

Whisper is kept only so the feature works before a key is added; for Nepali it
is not usable as dictation. Sarvam is the accurate path.

```
app ──(Firebase ID token + audio)──► worker ──► Workers AI (Whisper large-v3-turbo)
```

Transcription runs on **Cloudflare Workers AI**, which is included in the
Workers **Free** plan: 10,000 Neurons per day, reset at 00:00 UTC.
`whisper-large-v3-turbo` costs about 47 Neurons per audio minute, so the free
allowance is roughly **200 minutes of voice notes every day**. At a full minute
per note that is about 200 reports a day; even heavy use of ten notes a day
leaves more than 95% of the allowance untouched.

Saaras v4 auto-detects the language, so the same worker handles Nepali, English
and sentences that mix the two.

## What it does

`POST /transcribe` with a JSON body:

```json
{
  "audio": "<base64 of the WAV recording>",
  "mimeType": "audio/wav",
  "languageCode": "ne-NP",
  "alternativeLanguageCode": "en-US"
}
```

It verifies the `Authorization: Bearer <Firebase ID token>` header through
Identity Toolkit, splits the WAV into 28-second PCM chunks (Sarvam's REST limit
is 30 seconds), transcribes each and joins the text. Chunks go to Sarvam as
multipart `file`, `model=saaras:v4`, `mode=transcribe`. The `languageCode` hint
from the app is only used by the Whisper fallback.

Success:

```json
{ "transcript": "यो बाटोमा खाल्डो छ ...", "language": "ne" }
```

Errors keep a stable `code` so the app can show a friendly line:
`unauthorized`, `invalid-request`, `too-large`, `rate-limited`,
`transcription-failed`, `misconfigured`.

## Deploy

1. Put the Firebase **web** API key into `wrangler.toml` (`FIREBASE_API_KEY`).
2. Create a Sarvam key at <https://indus.sarvam.ai> (₹100 free credits) and store
   it as a secret — never in `wrangler.toml` or the app:

```bash
cd workers/transcribe-worker
npx wrangler secret put SARVAM_API_KEY
npx wrangler deploy
```

Without the secret the worker still deploys and runs on the free Whisper
fallback.

3. Point the app at the deployed URL:

```bash
flutter run --dart-define=TRANSCRIPTION_ENDPOINT=https://nagarsathi-transcribe.<subdomain>.workers.dev/transcribe
```

Without `TRANSCRIPTION_ENDPOINT` the recorder still records and attaches the
audio; only the automatic transcript is switched off (the wizard says so
instead of failing).

## Notes

- The free plan limits Worker CPU time per request; the transcription itself is
  an I/O call, so the only CPU work is base64 and header rewriting.
- The worker rejects bodies over 6 MB and applies a simple per-user limit of 20
  calls per five minutes so a retry loop cannot drain the day's allowance.
- Sarvam bills per second at ₹0.49/min after the free credits; a 60-second note
  costs about ₹0.49.
- The free fallback stays available: delete the secret to switch back to Workers
  AI.
- Other Nepali-capable options considered: AI4Bharat IndicConformer via the free
  government Bhashini portal (accurate but approval-gated), ElevenLabs Scribe
  (best benchmark WER, smaller free allowance) and Google Chirp 3 (60 free
  minutes/month).
