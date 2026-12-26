#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kokoro-onnx==0.4.9"]
# ///
"""The relay's voice: English in Kokoro's, on the processor. The relay starts it (RELAY_VOICE) and writes a JSON string per line to
its input; for each comes a WAV file, its length in 4 bytes before it. It ends by itself after IDLE seconds without work.

    uv run --script relay/voice.py "Hello."    # a check: writes hello.wav here. The first time it fetches the model, about 350 MB.
"""
import hashlib, io, json, os, select, sys, urllib.request, wave

IDLE = 900
SPEAKER, SPEED = "af_heart", 1.05
FROM = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/"
FILES = {"kokoro-v1.0.onnx": "7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5",
         "voices-v1.0.bin": "bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d"}
HERE = os.path.expanduser("~/.cache/claude-relay-voice")


def model():
    os.makedirs(HERE, exist_ok=True)
    for name, digest in FILES.items():
        path = os.path.join(HERE, name)
        if os.path.exists(path):
            continue
        urllib.request.urlretrieve(FROM + name, path + ".part")
        with open(path + ".part", "rb") as f:
            if hashlib.sha256(f.read()).hexdigest() != digest:
                sys.exit(f"{name} is not the file that was tested.")
        os.replace(path + ".part", path)
    from kokoro_onnx import Kokoro
    return Kokoro(*(os.path.join(HERE, name) for name in FILES))


def main():
    # the libraries may print: only sound goes to the relay
    out = os.fdopen(os.dup(1), "wb")
    os.dup2(2, 1)
    kokoro = model()

    def say(text):
        import numpy
        sound, rate = kokoro.create(text, voice=SPEAKER, speed=SPEED, lang="en-us")
        f = io.BytesIO()
        with wave.open(f, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(rate)
            w.writeframes((numpy.clip(sound, -1, 1) * 32767).astype("<i2").tobytes())
        return f.getvalue()

    if len(sys.argv) > 1:
        with open("hello.wav", "wb") as f:
            f.write(say(" ".join(sys.argv[1:])))
        return
    while select.select([sys.stdin], [], [], IDLE)[0] and (line := sys.stdin.readline()):
        try:
            wav = say(json.loads(line))
        except Exception as e:   # a sentence it cannot say: the app's own voice says it
            print("voice:", e, file=sys.stderr, flush=True)
            wav = b""
        out.write(len(wav).to_bytes(4, "big") + wav)
        out.flush()


if __name__ == "__main__":
    main()
