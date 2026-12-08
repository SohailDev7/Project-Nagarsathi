// NagarSathi voice-note transcription proxy.
//
// Two engines, chosen by which secret is configured:
//
//  * SARVAM_API_KEY set -> Sarvam Saaras v4. It is trained on Nepali and
//    Nepali-English code-mixing, where Whisper keeps getting Nepali wrong.
//    Sarvam gives ₹100 of free credits on signup (about 200 audio minutes at
//    ₹0.49/min), then ₹0.49 per minute.
//  * No key -> Cloudflare Workers AI whisper-large-v3-turbo, which is free on
//    the Workers Free plan (10,000 Neurons/day, ~200 audio minutes). It is
//    accurate for English and unreliable for Nepali, so it is only the
//    fallback that keeps the feature working before a key is added.
//
//   POST /transcribe  { audio, mimeType, languageCode, alternativeLanguageCode }
//   -> { transcript, language }
//
// The Firebase ID token is still verified so the free quota belongs to this
// app's citizens instead of anyone who finds the URL.

const MAX_BODY_BYTES = 6 * 1024 * 1024;
const RATE_WINDOW_MS = 5 * 60 * 1000;
const RATE_MAX_CALLS = 20;

// Whisper is trained on 30-second windows; 28 s keeps every chunk inside one.
const MAX_CHUNK_SECONDS = 28;

const MODEL = '@cf/openai/whisper-large-v3-turbo';
const SARVAM_URL = 'https://api.sarvam.ai/speech-to-text';

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === 'OPTIONS') {
      return new Response(null, { headers: corsHeaders() });
    }
    if (url.pathname !== '/transcribe') {
      return json({ code: 'not-found', error: 'Not found.' }, 404);
    }
    if (request.method !== 'POST') {
      return json({ code: 'invalid-request', error: 'Use POST.' }, 405);
    }
    if (!env.AI && !env.SARVAM_API_KEY) {
      return json(
        { code: 'misconfigured', error: 'No speech engine is configured.' },
        500,
      );
    }
    if (!env.FIREBASE_API_KEY || env.FIREBASE_API_KEY.startsWith('REPLACE_')) {
      return json(
        { code: 'misconfigured', error: 'Transcription is not set up.' },
        500,
      );
    }

    const token = bearerToken(request);
    if (!token) {
      return json({ code: 'unauthorized', error: 'Sign in first.' }, 401);
    }

    const uid = await verifyUser(token, env);
    if (!uid) {
      return json({ code: 'unauthorized', error: 'Sign in again.' }, 401);
    }

    if (await overLimit(uid)) {
      return json(
        { code: 'rate-limited', error: 'Too many voice notes. Try later.' },
        429,
      );
    }

    const raw = await request.text();
    if (raw.length > MAX_BODY_BYTES) {
      return json(
        { code: 'too-large', error: 'That recording is too long.' },
        413,
      );
    }

    let body;
    try {
      body = JSON.parse(raw);
    } catch (_) {
      return json({ code: 'invalid-request', error: 'Bad request body.' }, 400);
    }

    const audio = body?.audio;
    if (typeof audio !== 'string' || audio.length === 0) {
      return json({ code: 'invalid-request', error: 'Missing audio.' }, 400);
    }

    let bytes;
    try {
      bytes = fromBase64(audio);
    } catch (_) {
      return json({ code: 'invalid-request', error: 'Bad audio payload.' }, 400);
    }
    if (bytes.length === 0) {
      return json({ code: 'invalid-request', error: 'Empty audio.' }, 400);
    }

    const pieces = wavChunks(bytes) ?? [bytes];
    const parts = [];
    let language = '';
    // Only the Whisper fallback needs a language hint; Sarvam detects and
    // handles Nepali-English code-mixing on its own.
    const hint = normalizeLanguage(body?.languageCode);
    const engine = env.SARVAM_API_KEY ? 'sarvam' : 'whisper';

    for (const piece of pieces) {
      let result;
      try {
        result =
          engine === 'sarvam'
            ? await transcribeSarvam(piece, env)
            : await transcribeWhisper(piece, env, hint);
      } catch (error) {
        return json(
          {
            code: 'transcription-failed',
            error: String(error?.message ?? error).slice(0, 200),
          },
          502,
        );
      }
      if (result.text) parts.push(result.text);
      if (!language && result.language) language = result.language;
    }

    return json(
      {
        transcript: parts.join(' ').replace(/\s+/g, ' ').trim(),
        language: language || 'auto',
        engine,
      },
      200,
    );
  },
};

/**
 * Splits a PCM WAV into model-sized WAV files by rebuilding a 44-byte header
 * for each slice of samples. Anything that is not a plain PCM WAV is sent as
 * one piece and left to the model.
 */
export function wavChunks(bytes) {
  if (bytes.length <= 44) return null;
  if (ascii(bytes, 0, 4) !== 'RIFF' || ascii(bytes, 8, 4) !== 'WAVE') {
    return null;
  }

  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let fmt = null;
  let dataOffset = -1;
  let dataLength = 0;
  let offset = 12;

  while (offset + 8 <= bytes.length) {
    const id = ascii(bytes, offset, 4);
    const size = view.getUint32(offset + 4, true);
    const body = offset + 8;
    if (id === 'fmt ') {
      fmt = {
        channels: view.getUint16(body + 2, true),
        sampleRate: view.getUint32(body + 4, true),
        bitsPerSample: view.getUint16(body + 14, true),
      };
    } else if (id === 'data') {
      dataOffset = body;
      dataLength = Math.min(size, bytes.length - body);
      break;
    }
    offset = body + size + (size % 2);
  }

  if (!fmt || dataOffset < 0 || dataLength <= 0) return null;
  const { channels, sampleRate, bitsPerSample } = fmt;
  const blockAlign = channels * (bitsPerSample / 8);
  if (!channels || !sampleRate || !blockAlign) return null;

  const bytesPerChunk =
    Math.floor(sampleRate * MAX_CHUNK_SECONDS) * blockAlign;
  const chunks = [];
  for (
    let start = dataOffset;
    start < dataOffset + dataLength;
    start += bytesPerChunk
  ) {
    const end = Math.min(start + bytesPerChunk, dataOffset + dataLength);
    chunks.push(wrapWav(bytes.subarray(start, end), fmt));
  }
  return chunks.length > 0 ? chunks : null;
}

export function wrapWav(samples, fmt) {
  const header = new Uint8Array(44);
  const view = new DataView(header.buffer);
  const blockAlign = fmt.channels * (fmt.bitsPerSample / 8);
  writeAscii(header, 0, 'RIFF');
  view.setUint32(4, 36 + samples.length, true);
  writeAscii(header, 8, 'WAVE');
  writeAscii(header, 12, 'fmt ');
  view.setUint32(16, 16, true);
  view.setUint16(20, 1, true); // PCM
  view.setUint16(22, fmt.channels, true);
  view.setUint32(24, fmt.sampleRate, true);
  view.setUint32(28, fmt.sampleRate * blockAlign, true);
  view.setUint16(32, blockAlign, true);
  view.setUint16(34, fmt.bitsPerSample, true);
  writeAscii(header, 36, 'data');
  view.setUint32(40, samples.length, true);

  const out = new Uint8Array(header.length + samples.length);
  out.set(header, 0);
  out.set(samples, header.length);
  return out;
}

async function verifyUser(token, env) {
  try {
    const response = await fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(env.FIREBASE_API_KEY)}`,
      {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ idToken: token }),
      },
    );
    if (!response.ok) return null;
    const data = await response.json();
    const uid = data?.users?.[0]?.localId;
    return typeof uid === 'string' && uid.length > 0 ? uid : null;
  } catch (_) {
    return null;
  }
}

/**
 * Small per-citizen guard so a retry loop cannot eat the day's free Neurons.
 * The Cache API is per-colo best-effort, which is enough here: the hard ceiling
 * is the account's own daily allocation.
 */
async function overLimit(uid) {
  try {
    const cache = caches.default;
    const key = new Request(
      `https://rate.nagarsathi.internal/${encodeURIComponent(uid)}`,
    );
    const now = Date.now();
    const hit = await cache.match(key);
    let count = 0;
    let start = now;
    if (hit) {
      const data = await hit.json();
      if (now - Number(data?.start ?? 0) < RATE_WINDOW_MS) {
        count = Number(data?.count ?? 0);
        start = Number(data.start);
      }
    }
    count += 1;
    if (count > RATE_MAX_CALLS) return true;
    await cache.put(
      key,
      new Response(JSON.stringify({ count, start }), {
        headers: {
          'content-type': 'application/json',
          'cache-control': `max-age=${Math.ceil(RATE_WINDOW_MS / 1000)}`,
        },
      }),
    );
    return false;
  } catch (_) {
    return false;
  }
}

/// Sarvam Saaras v4, the Nepali-accurate engine. Auto language detection so
/// Nepali, English and mixed takes all work without a hint.
async function transcribeSarvam(piece, env) {
  const form = new FormData();
  form.append('file', new Blob([piece], { type: 'audio/wav' }), 'note.wav');
  form.append('model', 'saaras:v4');
  form.append('mode', 'transcribe');

  const response = await fetch(SARVAM_URL, {
    method: 'POST',
    headers: { 'api-subscription-key': env.SARVAM_API_KEY },
    body: form,
  });
  if (!response.ok) {
    const detail = await response.text();
    throw new Error(`Sarvam ${response.status}: ${detail.slice(0, 160)}`);
  }
  const data = await response.json();
  return {
    text: typeof data?.transcript === 'string' ? data.transcript.trim() : '',
    language: typeof data?.language_code === 'string' ? data.language_code : '',
  };
}

/// The free fallback: Workers AI Whisper. Good for English, weak for Nepali.
async function transcribeWhisper(piece, env, hint) {
  const run = (language) =>
    env.AI.run(MODEL, {
      audio: toBase64(piece),
      task: 'transcribe',
      ...(language ? { language } : {}),
      vad_filter: true,
    });

  let result = await run(hint);
  let text = typeof result?.text === 'string' ? result.text.trim() : '';
  // A mismatched hint can come back empty; a second pass without it lets the
  // model detect the language on its own instead of returning nothing.
  if (!text && hint) {
    result = await run('');
    text = typeof result?.text === 'string' ? result.text.trim() : '';
  }
  const detected = result?.transcription_info?.language;
  return {
    text,
    language: typeof detected === 'string' ? detected : '',
  };
}

/// `ne-NP`/`ne` -> `ne`, `en-US`/`en` -> `en`; anything else is left to the
/// model to detect.
function normalizeLanguage(value) {
  if (typeof value !== 'string') return '';
  const code = value.trim().toLowerCase().split(/[-_]/)[0];
  return code === 'ne' || code === 'en' ? code : '';
}

function bearerToken(request) {
  const header = request.headers.get('Authorization') || '';
  if (!header.toLowerCase().startsWith('bearer ')) return null;
  const token = header.slice(7).trim();
  return token.length > 0 ? token : null;
}

function fromBase64(value) {
  const binary = atob(value);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function toBase64(bytes) {
  let binary = '';
  const step = 0x8000;
  for (let i = 0; i < bytes.length; i += step) {
    binary += String.fromCharCode.apply(null, bytes.subarray(i, i + step));
  }
  return btoa(binary);
}

function ascii(bytes, start, length) {
  let value = '';
  for (let i = start; i < start + length && i < bytes.length; i += 1) {
    value += String.fromCharCode(bytes[i]);
  }
  return value;
}

function writeAscii(bytes, start, value) {
  for (let i = 0; i < value.length; i += 1) {
    bytes[start + i] = value.charCodeAt(i);
  }
}

function corsHeaders() {
  return {
    'access-control-allow-origin': '*',
    'access-control-allow-methods': 'POST, OPTIONS',
    'access-control-allow-headers': 'authorization, content-type',
    'access-control-max-age': '86400',
  };
}

function json(payload, status) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { 'content-type': 'application/json', ...corsHeaders() },
  });
}
