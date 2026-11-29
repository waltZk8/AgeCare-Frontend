"""Generate the local AgeCare alarm deterministically with the standard library."""
import math
from pathlib import Path
import struct
import wave


def main():
    root = Path(__file__).resolve().parents[1]
    rate = 16000
    samples = bytearray()
    for i in range(rate * 2):
        phase = (i % (rate // 4)) / rate
        gain = max(0, min(1, phase / .015, (.21 - phase) / .015))
        frequency = 840 if (i // (rate // 4)) % 2 == 0 else 1160
        samples.extend(struct.pack("<h", round(28000 * gain * math.sin(math.tau * frequency * phase))))
    for relative in ("assets/audio/agecare_help_alarm.wav",
                     "android/app/src/main/res/raw/agecare_help_alarm.wav"):
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        with wave.open(str(path), "wb") as audio:
            audio.setparams((1, 2, rate, 0, "NONE", "not compressed"))
            audio.writeframes(samples)


if __name__ == "__main__":
    main()
