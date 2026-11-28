"""Generate the Patch Day voice lines with Gradium text-to-speech (stdlib only).

Reads demo/patch_day/story.json and writes, for every line, a mono 16-bit PCM WAV to
demo/patch_day/audio/voice/<id>.wav, plus demo/patch_day/audio/voice/voices.json: each speaker's
chosen voice id, and for each line its speaker, text, sha1 of the text, file and duration_sec.
The API key comes from the GRADIUM_KEY environment variable. It is never printed or written.

Run from the workspace root (the folder holding .tools/ and liveforge-godot/):

  set -a; . ./.tools/.env; set +a; python -I liveforge-godot/tools/make_voices.py
  python -I liveforge-godot/tools/make_voices.py --dry-run     list the work (no key, no network)
  python -I liveforge-godot/tools/make_voices.py --check       verify the WAVs (no key, no network)

Flags (combine with the env line above when they make API calls):
  --force       regenerate every line, keeping each speaker's voice
  --only ID     regenerate just that line (e.g. --only keep_1)
  --redesign    design new voices for the speakers involved, and regenerate their lines
  --dry-run     print the voices to design and the lines to generate, then stop

Idempotent: a line is skipped when its WAV exists and the manifest holds the same text sha1,
speaker and voice id. Voices are reused from the manifest; a speaker's voice is designed again
only when it is missing, when its description changes, or with --redesign.

Voices: each speaker gets a Gradium Voice Design voice (POST /voice-generator/generate), from the
five-part hint in CAST (who, role, accent, mood, sound) followed by the speaker's `voice` text in
story.json. The first ready candidate that synthesises is kept. If Voice Design is unavailable,
the best-matching catalog voice from GET /voices/ is used instead. Candidate voices
(vox_emb_...) are deleted by Gradium 30 days after they are made. The WAVs stay, but
regenerating a line after that needs --redesign, which changes that speaker's voice. To keep a
voice for good, convert it with POST /voices/from-embedding (uses a custom-voice slot).

Spoken text: ALL-CAPS words ("WHO", "FINE") are sent in title case so they are not read as
acronyms. story.json itself is never changed, and the sha1 is of the story text.
"""
import argparse
import array
import hashlib
import http.client
import json
import math
import os
import re
import struct
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STORY = os.path.join(ROOT, "demo", "patch_day", "story.json")
OUT_DIR = os.path.join(ROOT, "demo", "patch_day", "audio", "voice")
MANIFEST = os.path.join(OUT_DIR, "voices.json")
RES_DIR = "res://demo/patch_day/audio/voice/"

BASE = "https://api.gradium.ai/api"
RETRIES = 2                 # extra attempts on 429/5xx/network errors only
N_SAMPLES = 2               # candidates per speaker; the first that works is kept
CFG_SCALE = 8.0             # follow the description closely (docs: 8-12 for one pick)
READY_TIMEOUT_S = 120.0
CANDIDATE_TEXT_CAP = 100    # candidates only accept up to 100 characters per request
MIN_S, MAX_S, MIN_RMS = 0.8, 8.0, 0.01
MIN_RATE, MAX_RATE = 22050, 48000

# Five-part hints (who, role, accent, mood, sound), sent before the story's own description.
# padding_bonus: negative is faster, positive is slower. `stock` is only for the catalog fallback.
CAST = {
    "patchy": {
        "hint": "Masculine, elderly. Goofy cartoon wizard. Standard British accent. Excited, panicky, "
                "silly. A high, wobbly, crackly voice with a fast, bouncy pace.",
        "padding_bonus": -0.4,
        "stock": {"gender": "male", "words": ["old", "elderly", "senior", "grandpa", "wizard", "quirky",
                                              "energetic", "playful", "character", "british"]}},
    "byte": {
        "hint": "Masculine, young adult. Cartoon knight. Standard American accent. Deadpan, sleepy, "
                "friendly. A flat, mellow, medium-low voice with a slow, dry delivery.",
        "padding_bonus": 0.3,
        "stock": {"gender": "male", "words": ["young", "calm", "relaxed", "casual", "dry", "friendly",
                                              "american"]}},
    "batty": {
        "hint": "Gender neutral, child. Tiny cartoon bat. Standard American accent. Giggly, hyperactive. "
                "A very high, squeaky, chirpy voice with a very fast pace.",
        "padding_bonus": -0.8,
        "stock": {"gender": "female", "words": ["child", "kid", "young", "high", "bright", "cheerful",
                                                "playful", "energetic", "bubbly"]}},
    "caster": {
        "hint": "Masculine, middle-aged. Snooty cartoon painter. Posh British accent. Theatrical, "
                "haughty, dramatic. A bright, nasal, plummy voice with a grand, drawn-out delivery.",
        "padding_bonus": 0.2,
        "stock": {"gender": "male", "words": ["posh", "british", "theatrical", "dramatic", "refined",
                                              "narration", "expressive"]}},
    "warden": {
        "hint": "Masculine, middle-aged. Grumpy cartoon giant. Standard American accent. Cranky, "
                "grumbling, silly. A very low, booming, gravelly voice with a slow, heavy pace.",
        "padding_bonus": 0.4,
        "stock": {"gender": "male", "words": ["deep", "low", "gravelly", "booming", "rough", "gruff",
                                              "strong", "mature"]}},
}

KEY = ""
REQUESTS = 0
JSON_CONFIG_AS_STRING = False   # the TTS reference shows json_config as a string, the guides as an object
TTS_FORMAT = "wav"              # falls back to "pcm" (48 kHz s16le mono) wrapped by us


class ApiError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status


def redact(text):
    text = str(text)
    return text.replace(KEY, "[redacted]") if KEY else text


def sha1(text):
    return hashlib.sha1(text.encode("utf-8")).hexdigest()


def request(method, path, body=None, query=None):
    """One API call with a couple of retries on transient errors. Returns (content_type, bytes)."""
    global REQUESTS
    url = BASE + path + ("?" + urllib.parse.urlencode(query) if query else "")
    data = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {"x-api-key": KEY, "Accept": "*/*", "User-Agent": "patchday-voices/1.0"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    for attempt in range(RETRIES + 1):
        REQUESTS += 1
        req = urllib.request.Request(url, data=data, method=method, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                return r.headers.get("Content-Type", ""), r.read()
        except urllib.error.HTTPError as e:
            detail = e.read()[:400].decode("utf-8", "replace").strip()
            retryable = e.code in (429, 502, 503, 504) or (e.code == 500 and "api key" not in detail.lower())
            err = ApiError(e.code, redact(f"HTTP {e.code} on {method} {path}: {detail}"))
        except (urllib.error.URLError, http.client.HTTPException, OSError) as e:
            retryable = True
            err = ApiError(None, redact(f"network error on {method} {path}: {type(e).__name__}: {e}"))
        if not retryable or attempt == RETRIES:
            raise err
        time.sleep(2.0 * (attempt + 1))
    raise AssertionError("unreachable")


def api_json(method, path, body=None, query=None):
    _, raw = request(method, path, body, query)
    return json.loads(raw.decode("utf-8")) if raw else None


# ---------------------------------------------------------------- story and manifest

def load_story():
    with open(STORY, encoding="utf-8") as f:
        story = json.load(f)
    speakers = story["speakers"]
    lines, seen = [], set()
    for chapter, items in story["chapters"].items():
        for item in items:
            lid, sp, text = item["id"], item["speaker"], item["text"]
            if not re.fullmatch(r"[a-z0-9_]+", lid):
                sys.exit(f"error: line id {lid!r} is not a safe file name")
            if lid in seen:
                sys.exit(f"error: duplicate line id {lid!r}")
            if sp not in speakers:
                sys.exit(f"error: line {lid} uses unknown speaker {sp!r}")
            seen.add(lid)
            lines.append({"id": lid, "speaker": sp, "text": text, "chapter": chapter})
    return speakers, lines


def voice_prompt(sp, speakers):
    hint = CAST.get(sp, {}).get("hint", "")
    prompt = (hint + " " + speakers[sp].get("voice", "")).strip()
    return prompt[:500]


def load_manifest():
    try:
        with open(MANIFEST, encoding="utf-8") as f:
            m = json.load(f)
    except (OSError, ValueError):
        m = {}
    m.setdefault("speakers", {})
    m.setdefault("lines", {})
    return m


def save_manifest(m, lines):
    order = [l["id"] for l in lines]
    m["lines"] = {lid: m["lines"][lid] for lid in order if lid in m["lines"]}
    m["note"] = "Written by tools/make_voices.py. Voice ids are Gradium voice ids; no key is stored."
    out = {"note": m["note"], "speakers": m["speakers"], "lines": m["lines"]}
    tmp = MANIFEST + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, MANIFEST)


def wav_path(lid):
    return os.path.join(OUT_DIR, lid + ".wav")


def spoken(text):
    return re.sub(r"\b[A-Z]{2,}\b", lambda m: m.group(0).capitalize(), text)


# ---------------------------------------------------------------- voices

def design_voices(sps, speakers):
    """Voice Design: one generate call per speaker, then poll until the candidates are ready.
    Returns {speaker: entry}; entry["spare"] holds the other ready candidates."""
    made = {}
    for sp in sps:
        prompt = voice_prompt(sp, speakers)
        try:
            res = api_json("POST", "/voice-generator/generate", {
                "prompt": prompt, "language": "en", "n_samples": N_SAMPLES,
                "json_config": {"cfg_scale": CFG_SCALE}})
        except ApiError as e:
            if e.status == 401:
                raise
            print(f"  voice design failed for {sp}: {e}")
            continue
        ids = [c["embedding_id"] for c in (res or {}).get("embeddings", [])]
        if not ids:
            print(f"  voice design returned no candidates for {sp}")
            continue
        made[sp] = {"prompt": prompt, "ids": ids,
                    "expires_at": res["embeddings"][0].get("expires_at")}
        print(f"  designing {sp}: {len(ids)} candidate(s)")
    if not made:
        return {}

    pending = {i for v in made.values() for i in v["ids"]}
    ready = set()
    deadline = time.monotonic() + READY_TIMEOUT_S
    while pending and time.monotonic() < deadline:
        time.sleep(2.0)
        res = api_json("GET", "/voice-generator/embeddings", query={"limit": 100})
        listed = {e["embedding_id"]: e for e in (res or {}).get("embeddings", [])} \
            if isinstance(res, dict) else {e["embedding_id"]: e for e in (res or [])}
        for i in list(pending):
            if i in listed and listed[i].get("ready"):
                ready.add(i)
                pending.discard(i)
        for i in [i for i in pending if i not in listed]:   # not in the first page: ask directly
            one = api_json("GET", "/voice-generator/embeddings", query={"embedding_id": i})
            found = (one or {}).get("embeddings", [])
            if found and found[0].get("ready"):
                ready.add(i)
                pending.discard(i)
        # Stop early once every speaker has its first candidate ready.
        if all(v["ids"][0] in ready for v in made.values()):
            break

    out = {}
    for sp, v in made.items():
        ok = [i for i in v["ids"] if i in ready]
        if not ok:
            print(f"  no candidate became ready for {sp} within {READY_TIMEOUT_S:.0f} s")
            continue
        out[sp] = {"name": speakers[sp].get("name", sp), "voice_id": ok[0], "source": "voice-design",
                   "prompt": v["prompt"], "prompt_sha1": sha1(v["prompt"]), "expires_at": v["expires_at"],
                   "spare": ok[1:]}
    return out


_CATALOG = None


def pick_stock(sp, speakers, used):
    """Fallback: the best-scoring English catalog voice not already used by another speaker."""
    global _CATALOG
    if _CATALOG is None:
        _CATALOG = api_json("GET", "/voices/", query={"include_catalog": "true", "limit": 500}) or []
    want = CAST.get(sp, {}).get("stock", {"gender": "", "words": []})
    best, best_score = None, -1
    for v in _CATALOG:
        if v["uid"] in used:
            continue
        lang = (v.get("language") or "").lower()
        if lang and not lang.startswith("en"):
            continue
        tags = [(t.get("category") or "").lower() + ":" + (t.get("value") or "").lower() for t in v.get("tags") or []]
        hay = " ".join([v.get("name") or "", v.get("description") or ""] + tags).lower()
        score = sum(1 for w in want["words"] if re.search(r"\b" + re.escape(w) + r"\b", hay))
        if want["gender"] and re.search(r"\b" + want["gender"] + r"\b", hay):
            score += 3
        if score > best_score:
            best, best_score = v, score
    if best is None:
        return None
    prompt = voice_prompt(sp, speakers)
    return {"name": speakers[sp].get("name", sp), "voice_id": best["uid"], "source": "catalog",
            "catalog_name": best.get("name"), "prompt": prompt, "prompt_sha1": sha1(prompt), "spare": []}


# ---------------------------------------------------------------- audio

def parse_wav(raw):
    """Parse a (possibly streamed) WAV. Streamed headers carry placeholder sizes, so the data chunk
    runs to the end of the body when its size is 0, 0xFFFFFFFF or too large. Returns (rate, mono pcm)."""
    if raw[:4] != b"RIFF" or raw[8:12] != b"WAVE":
        raise ValueError("response is not a WAV: " + redact(raw[:120].decode("utf-8", "replace")))
    pos, fmt, data = 12, None, None
    while pos + 8 <= len(raw):
        cid, size = raw[pos:pos + 4], struct.unpack("<I", raw[pos + 4:pos + 8])[0]
        pos += 8
        if cid == b"fmt ":
            fmt = struct.unpack("<HHIIHH", raw[pos:pos + 16])
        elif cid == b"data":
            end = len(raw) if size in (0, 0xFFFFFFFF) or pos + size > len(raw) else pos + size
            data = raw[pos:end]
            break
        pos += size + (size & 1)
    if fmt is None or data is None:
        raise ValueError("WAV has no fmt or data chunk")
    audio_format, channels, rate, _, block_align, bits = fmt
    if audio_format not in (1, 0xFFFE) or bits != 16:
        raise ValueError(f"unsupported WAV encoding (format {audio_format}, {bits} bit)")
    data = data[:len(data) - len(data) % block_align]
    if channels > 1:
        a = samples(data)
        a = array.array("h", (sum(a[i:i + channels]) // channels for i in range(0, len(a), channels)))
        data = to_bytes(a)
    return rate, data


def samples(pcm):
    a = array.array("h")
    a.frombytes(pcm)
    if sys.byteorder == "big":
        a.byteswap()
    return a


def to_bytes(a):
    if sys.byteorder == "big":
        a = array.array("h", a)
        a.byteswap()
    return a.tobytes()


def tts(voice_id, text, padding_bonus):
    """POST /speech/tts. Returns (rate, mono 16-bit pcm)."""
    global JSON_CONFIG_AS_STRING, TTS_FORMAT
    for _ in range(3):
        body = {"text": text, "voice_id": voice_id, "output_format": TTS_FORMAT,
                "only_audio": True, "model_name": "default"}
        if padding_bonus:
            cfg = {"padding_bonus": padding_bonus}
            body["json_config"] = json.dumps(cfg) if JSON_CONFIG_AS_STRING else cfg
        try:
            ctype, raw = request("POST", "/speech/tts", body)
        except ApiError as e:
            msg = str(e).lower()
            if "json_config" in msg and padding_bonus and not JSON_CONFIG_AS_STRING and e.status in (400, 422, 500):
                JSON_CONFIG_AS_STRING = True
                continue
            if "output_format" in msg and TTS_FORMAT == "wav" and e.status in (400, 422, 500):
                TTS_FORMAT = "pcm"
                continue
            raise
        if TTS_FORMAT == "pcm":
            return 48000, raw[:len(raw) - len(raw) % 2]
        if raw[:4] != b"RIFF" and "pcm" in ctype.lower():
            return 48000, raw[:len(raw) - len(raw) % 2]
        return parse_wav(raw)
    raise ApiError(None, "TTS request shape was not accepted")


def write_wav(path, rate, pcm):
    tmp = path + ".tmp"
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm)
    os.replace(tmp, path)


def inspect(path):
    with wave.open(path, "rb") as w:
        ch, width, rate, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        pcm = w.readframes(n)
    a = samples(pcm) if width == 2 else array.array("h")
    rms = math.sqrt(sum(s * s for s in a) / len(a)) / 32768.0 if len(a) else 0.0
    return {"channels": ch, "width": width, "rate": rate, "duration": n / rate if rate else 0.0, "rms": rms}


# ---------------------------------------------------------------- commands

def check(lines, manifest):
    """Listen-proxy check: opens with wave, mono 16-bit, rate in range, 0.8-8 s, not silent."""
    problems = 0
    print(f"{'line':<10} {'speaker':<8} {'sec':>5} {'Hz':>6} {'rms':>6}  status")
    for l in lines:
        path, issues = wav_path(l["id"]), []
        if not os.path.isfile(path):
            print(f"{l['id']:<10} {l['speaker']:<8} {'-':>5} {'-':>6} {'-':>6}  FAIL (missing)")
            problems += 1
            continue
        try:
            info = inspect(path)
        except (OSError, EOFError, wave.Error) as e:
            print(f"{l['id']:<10} {l['speaker']:<8} {'-':>5} {'-':>6} {'-':>6}  FAIL ({type(e).__name__}: {e})")
            problems += 1
            continue
        if info["channels"] != 1 or info["width"] != 2:
            issues.append(f"{info['channels']} ch, {8 * info['width']} bit")
        if not MIN_RATE <= info["rate"] <= MAX_RATE:
            issues.append("sample rate out of range")
        if not MIN_S <= info["duration"] <= MAX_S:
            issues.append("duration out of range")
        if info["rms"] <= MIN_RMS:
            issues.append("silent")
        entry = manifest["lines"].get(l["id"], {})
        if entry.get("sha1") != sha1(l["text"]):
            issues.append("manifest sha1 stale")
        problems += bool(issues)
        print(f"{l['id']:<10} {l['speaker']:<8} {info['duration']:5.2f} {info['rate']:6d} {info['rms']:6.3f}  "
              + ("ok" if not issues else "FAIL (" + ", ".join(issues) + ")"))
    ids = {}
    for sp in sorted({l["speaker"] for l in lines}):
        vid = manifest["speakers"].get(sp, {}).get("voice_id")
        if not vid:
            print(f"speaker {sp}: no voice id in the manifest")
            problems += 1
        elif vid in ids:
            print(f"speaker {sp}: same voice id as {ids[vid]}")
            problems += 1
        else:
            ids[vid] = sp
    print(f"voices: {len(ids)} distinct voice ids for {len({l['speaker'] for l in lines})} speakers")
    return problems


def main():
    global KEY
    ap = argparse.ArgumentParser(description="Generate Patch Day voice lines with Gradium TTS.")
    ap.add_argument("--force", action="store_true", help="regenerate every line (keeps voices)")
    ap.add_argument("--only", metavar="ID", help="regenerate just this line id")
    ap.add_argument("--redesign", action="store_true", help="design new voices for the speakers involved")
    ap.add_argument("--dry-run", action="store_true", help="list the work and stop")
    ap.add_argument("--check", action="store_true", help="verify the generated WAVs and stop")
    args = ap.parse_args()

    speakers, lines = load_story()
    if args.only and args.only not in {l["id"] for l in lines}:
        sys.exit(f"error: no line with id {args.only!r} in story.json")
    selected = [l for l in lines if not args.only or l["id"] == args.only]
    manifest = load_manifest()

    if args.check:
        sys.exit(1 if check(selected, manifest) else 0)

    used_sps = sorted({l["speaker"] for l in selected}, key=list(speakers).index)
    redesign = [sp for sp in used_sps if args.redesign
                or not manifest["speakers"].get(sp, {}).get("voice_id")
                or manifest["speakers"][sp].get("prompt_sha1") != sha1(voice_prompt(sp, speakers))]

    def stale(l):
        e = manifest["lines"].get(l["id"], {})
        vid = manifest["speakers"].get(l["speaker"], {}).get("voice_id")
        return (not os.path.isfile(wav_path(l["id"])) or e.get("sha1") != sha1(l["text"])
                or e.get("speaker") != l["speaker"] or e.get("voice_id") != vid)

    work = [l for l in selected if args.force or args.only or l["speaker"] in redesign or stale(l)]
    print(f"{len(lines)} lines in story.json; {len(work)} to generate; voices to design: "
          + (", ".join(redesign) if redesign else "none"))
    for l in work:
        print(f"  {l['id']:<10} {l['speaker']:<8} {l['text']}")
    if args.dry_run:
        return 0

    KEY = os.environ.get("GRADIUM_KEY", "").strip()
    if not KEY:
        print("error: GRADIUM_KEY is not set. Run from the workspace root with:\n"
              "  set -a; . ./.tools/.env; set +a; python -I liveforge-godot/tools/make_voices.py",
              file=sys.stderr)
        return 2
    if not work:
        print("nothing to do: every line is up to date")
        return 0
    os.makedirs(OUT_DIR, exist_ok=True)

    voices = {sp: dict(manifest["speakers"][sp], spare=[]) for sp in used_sps
              if sp not in redesign and manifest["speakers"].get(sp, {}).get("voice_id")}
    need = [sp for sp in redesign if any(l["speaker"] == sp for l in work)]
    if need:
        print("voice design:")
        try:
            voices.update(design_voices(need, speakers))
        except ApiError as e:
            print(f"error: {e}", file=sys.stderr)
            return 1
        for sp in need:
            if sp not in voices:
                taken = {v["voice_id"] for v in voices.values()}
                try:
                    pick = pick_stock(sp, speakers, taken)
                except ApiError as e:
                    print(f"  catalog fallback failed for {sp}: {e}")
                    pick = None
                if pick:
                    voices[sp] = pick
                    print(f"  {sp}: catalog voice {pick['catalog_name']} ({pick['voice_id']})")
        for sp in need:
            if sp in voices:
                manifest["speakers"][sp] = {k: v for k, v in voices[sp].items() if k != "spare"}

    failures = []
    for l in work:
        sp, lid = l["speaker"], l["id"]
        v = voices.get(sp)
        if not v:
            failures.append((lid, "no voice for speaker " + sp))
            print(f"  {lid:<10} FAILED: no voice for {sp}")
            continue
        text = spoken(l["text"])
        if v["voice_id"].startswith("vox_emb_") and len(text) > CANDIDATE_TEXT_CAP:
            failures.append((lid, f"text over {CANDIDATE_TEXT_CAP} characters for a candidate voice"))
            print(f"  {lid:<10} FAILED: text over {CANDIDATE_TEXT_CAP} characters")
            continue
        while True:
            try:
                rate, pcm = tts(v["voice_id"], text, CAST.get(sp, {}).get("padding_bonus", 0.0))
                break
            except ApiError as e:
                if e.status == 404 and v.get("spare"):
                    print(f"  {sp}: candidate {v['voice_id']} did not work ({e}); trying the next one")
                    v["voice_id"] = v["spare"].pop(0)
                    manifest["speakers"][sp]["voice_id"] = v["voice_id"]
                    continue
                rate, pcm = None, str(e)
                break
            except ValueError as e:
                rate, pcm = None, str(e)
                break
        if rate is None:
            failures.append((lid, pcm))
            print(f"  {lid:<10} FAILED: {pcm}")
            continue
        if not MIN_RATE <= rate <= MAX_RATE:
            failures.append((lid, f"sample rate {rate} Hz out of range"))
            print(f"  {lid:<10} FAILED: sample rate {rate} Hz")
            continue
        write_wav(wav_path(lid), rate, pcm)
        dur = round(len(pcm) / 2 / rate, 3)
        manifest["lines"][lid] = {"speaker": sp, "text": l["text"], "sha1": sha1(l["text"]),
                                  "file": RES_DIR + lid + ".wav", "duration_sec": dur,
                                  "voice_id": v["voice_id"]}
        save_manifest(manifest, lines)
        print(f"  {lid:<10} {sp:<8} {dur:5.2f} s  {rate} Hz")

    save_manifest(manifest, lines)
    print(f"API requests made: {REQUESTS}")
    if failures:
        print(f"{len(failures)} line(s) failed:")
        for lid, why in failures:
            print(f"  {lid}: {why}")
    print()
    problems = check(selected, manifest)
    return 1 if failures or problems else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except Exception as e:  # never let a traceback carry the key
        print("error: " + redact(f"{type(e).__name__}: {e}"), file=sys.stderr)
        sys.exit(1)
