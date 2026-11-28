#!/usr/bin/env python3
"""Serveur TTS Kokoro pour VocalAI.

Charge le modèle une seule fois, puis répond en WAV sur /speak.
Écrit une ligne JSON sur stdout quand il est prêt : {"port": 12345}
"""

import argparse
import io
import json
import os
import re
import signal
import sys
import threading
import time
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import numpy as np

MODEL = None
CONFIG = {"voice": "ff_siwis", "lang": "f", "speed": 1.0, "sample_rate": 24000}
LOCK = threading.Lock()


def log(*args):
    print(*args, file=sys.stderr, flush=True)


def split_sentences(text, max_chars=200):
    text = re.sub(r"\s+", " ", text).strip()
    if not text:
        return []
    parts = re.split(r"(?<=[.!?…])\s+", text)
    chunks, current = [], ""
    for part in parts:
        if not part:
            continue
        candidate = (current + " " + part).strip() if current else part
        if len(candidate) <= max_chars:
            current = candidate
        else:
            if current:
                chunks.append(current)
            if len(part) <= max_chars:
                current = part
            else:
                # Very long sentence: cut on commas, then hard cut.
                pieces = [p.strip() for p in re.split(r"(?<=,)\s+", part) if p.strip()]
                current = ""
                for piece in pieces:
                    while len(piece) > max_chars:
                        chunks.append(piece[:max_chars])
                        piece = piece[max_chars:]
                    if len((current + " " + piece).strip()) <= max_chars:
                        current = (current + " " + piece).strip()
                    else:
                        if current:
                            chunks.append(current)
                        current = piece
    if current:
        chunks.append(current)
    return chunks


def synthesize(text, speed):
    chunks = split_sentences(text)
    if not chunks:
        return b""

    pieces = []
    rate = CONFIG["sample_rate"]
    with LOCK:
        for chunk in chunks:
            for result in MODEL.generate(
                text=chunk,
                voice=CONFIG["voice"],
                speed=speed,
                lang_code=CONFIG["lang"],
                split_pattern=r"\n+",
            ):
                audio = np.array(result.audio, dtype=np.float32).reshape(-1)
                rate = int(getattr(result, "sample_rate", rate) or rate)
                if audio.size:
                    pieces.append(audio)

    if not pieces:
        return b""

    audio = np.concatenate(pieces)
    peak = float(np.max(np.abs(audio))) if audio.size else 0.0
    if peak > 1.0:
        audio = audio / peak
    pcm = (np.clip(audio, -1.0, 1.0) * 32767.0).astype(np.int16)

    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(rate)
        handle.writeframes(pcm.tobytes())
    return buffer.getvalue()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def _json(self, status, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/health"):
            self._json(
                200,
                {
                    "ready": MODEL is not None,
                    "voice": CONFIG["voice"],
                    "sample_rate": CONFIG["sample_rate"],
                },
            )
        else:
            self._json(404, {"error": "not found"})

    def do_POST(self):
        if not self.path.startswith("/speak"):
            self._json(404, {"error": "not found"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            payload = json.loads(self.rfile.read(length) or b"{}")
            text = str(payload.get("text", "")).strip()
            speed = float(payload.get("speed", CONFIG["speed"]))
            if not text:
                self._json(400, {"error": "text manquant"})
                return
            wav = synthesize(text, speed)
            if not wav:
                self._json(500, {"error": "aucun audio généré"})
                return
            self.send_response(200)
            self.send_header("Content-Type", "audio/wav")
            self.send_header("Content-Length", str(len(wav)))
            self.end_headers()
            self.wfile.write(wav)
        except Exception as exc:  # noqa: BLE001
            log("erreur:", repr(exc))
            self._json(500, {"error": str(exc)})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", default="mlx-community/Kokoro-82M-bf16")
    parser.add_argument("--voice", default="ff_siwis")
    parser.add_argument("--lang", default="f")
    parser.add_argument("--speed", type=float, default=1.0)
    parser.add_argument("--port", type=int, default=0)
    parser.add_argument("--no-warmup", action="store_true")
    args = parser.parse_args()

    CONFIG["voice"] = args.voice
    CONFIG["lang"] = args.lang
    CONFIG["speed"] = args.speed

    log("chargement du modèle", args.model)
    import contextlib

    from mlx_audio.tts.utils import load_model

    global MODEL
    # The library prints progress on stdout; keep stdout for our JSON line.
    with contextlib.redirect_stdout(sys.stderr):
        MODEL = load_model(args.model)

        if not args.no_warmup:
            log("préparation…")
            try:
                synthesize("Bonjour.", args.speed)
            except Exception as exc:  # noqa: BLE001
                log("warmup ignoré:", repr(exc))

    server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    port = server.server_address[1]
    print(json.dumps({"port": port, "voice": CONFIG["voice"]}), flush=True)

    signal.signal(signal.SIGTERM, lambda *_: os._exit(0))

    # Exit with the app: if the parent disappears we are reparented to launchd.
    def watch_parent():
        while True:
            time.sleep(2)
            if os.getppid() == 1:
                os._exit(0)

    threading.Thread(target=watch_parent, daemon=True).start()
    server.serve_forever()


if __name__ == "__main__":
    main()
