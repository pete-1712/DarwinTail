#!/usr/bin/env python3
"""Deterministic Acoustic Voice-Transfer Fixture Generator (V1-V10 corpus).

Generates mono PCM16 WAV fixtures at both 48000 Hz (speaker playback / AudioWorklet)
and 16000 Hz (direct 0x10 digital WebSocket injection) under:
    .loop/voice_loopback/fixtures/
plus a manifest.json index with exact reference texts, expected metrics, and
measured signal statistics.

Uses macOS `/usr/bin/say` and `/opt/homebrew/bin/ffmpeg` with zero external Python deps.
"""
from __future__ import annotations

import argparse
import array
import json
import math
import pathlib
import subprocess
import sys
import tempfile
import time
import wave
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / ".loop" / "voice_loopback" / "fixtures"
SAY_BIN = "/usr/bin/say"
FFMPEG_BIN = "/opt/homebrew/bin/ffmpeg"
DEFAULT_VOICE = "Samantha"
DEFAULT_RATE = 165
PAD_MS = 250

CORPUS: list[dict[str, Any]] = [
    {
        "id": "V1_clean",
        "group": "V1",
        "text": "Hello from Glide acoustic loopback test.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "expected": ["wer", "cer", "firstWordRetained", "lastWordRetained"],
    },
    {
        "id": "V2_plosive",
        "group": "V2",
        "text": "Pop! Please put paperclips properly.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "expected": ["firstWordRetained", "wer", "cer"],
    },
    {
        "id": "V3_sibilant",
        "group": "V3",
        "text": "Six sizzling shells shimmer softly.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "expected": ["wer", "cer", "aaResamplerClean"],
    },
    {
        "id": "V4_long",
        "group": "V4",
        "text": (
            "The morning briefing starts with a quick review of system telemetry "
            "and network latency across all connected nodes. Next, we verify that "
            "audio streaming remains crisp during longer dictation sessions without "
            "dropping early words, clipping loud peaks, or duplicating phrases when "
            "partial windows are finalized on device."
        ),
        "kind": "speech",
        "rate": 160,
        "target_peak_dbfs": -6.0,
        "expected": ["transcriptPartial", "batchWindowReuse", "wer", "cer"],
    },
    {
        "id": "V5_soft",
        "group": "V5",
        "text": "Testing microphone gain levels one two three.",
        "kind": "speech",
        "target_peak_dbfs": -18.0,
        "expected": ["wer", "cer", "rmsDbfs", "peakDbfs"],
    },
    {
        "id": "V5_norm",
        "group": "V5",
        "text": "Testing microphone gain levels one two three.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "expected": ["wer", "cer", "rmsDbfs", "peakDbfs"],
    },
    {
        "id": "V5_loud",
        "group": "V5",
        "text": "Testing microphone gain levels one two three.",
        "kind": "speech",
        "target_peak_dbfs": 0.0,
        "expected": ["wer", "cer", "rmsDbfs", "peakDbfs", "clipped"],
    },
    {
        "id": "V6_noise_15db",
        "group": "V6",
        "text": "Open the terminal and check build status.",
        "kind": "noise_mix",
        "snr_db": 15.0,
        "target_peak_dbfs": -6.0,
        "noise_seed": 15001,
        "expected": ["wer", "cer", "snrDb"],
    },
    {
        "id": "V6_noise_8db",
        "group": "V6",
        "text": "Open the terminal and check build status.",
        "kind": "noise_mix",
        "snr_db": 8.0,
        "target_peak_dbfs": -6.0,
        "noise_seed": 8002,
        "expected": ["wer", "cer", "snrDb"],
    },
    {
        "id": "V7_burst_1",
        "group": "V7",
        "text": "First quick burst check.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "burst_gap_ms": 1500,
        "expected": ["pttColdStartMs", "wer"],
    },
    {
        "id": "V7_burst_2",
        "group": "V7",
        "text": "Second quick burst check.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "burst_gap_ms": 1500,
        "expected": ["pttColdStartMs", "wer"],
    },
    {
        "id": "V7_burst_3",
        "group": "V7",
        "text": "Third quick burst check.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "burst_gap_ms": 1500,
        "expected": ["pttColdStartMs", "wer"],
    },
    {
        "id": "V8_cmd_base",
        "group": "V8",
        "text": "Keep this sentence for deletion.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "expected": ["dictatedText"],
    },
    {
        "id": "V8_cmd_delete",
        "group": "V8",
        "text": "delete that",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "expected": ["erasedPrevious"],
    },
    {
        "id": "V8_cmd_undo",
        "group": "V8",
        "text": "undo",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "expected": ["undidLastEdit"],
    },
    {
        "id": "V9_vocab",
        "group": "V9",
        "text": "Tailscale WebRTC VideoToolbox Parakeet.",
        "kind": "speech",
        "target_peak_dbfs": -6.0,
        "expected": ["wer", "cer", "vocabRetention"],
    },
    {
        "id": "V10_silence",
        "group": "V10",
        "text": "",
        "kind": "silence",
        "duration_ms": 3000,
        "expected": ["emptyTranscript"],
    },
]


def _read_wav_int16(path: pathlib.Path) -> tuple[array.array, int]:
    with wave.open(str(path), "rb") as wf:
        sr = wf.getframerate()
        if wf.getnchannels() != 1 or wf.getsampwidth() != 2:
            raise ValueError(f"Expected mono PCM16 WAV: {path}")
        raw = wf.readframes(wf.getnframes())
    samples = array.array("h")
    samples.frombytes(raw)
    if sys.byteorder != "little":
        samples.byteswap()
    return samples, sr


def _write_wav_int16(path: pathlib.Path, samples: array.array, sample_rate: int) -> None:
    out = array.array("h", samples)
    if sys.byteorder != "little":
        out.byteswap()
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(out.tobytes())


def _rms(samples: array.array) -> float:
    if not samples:
        return 0.0
    acc = 0.0
    for s in samples:
        acc += float(s) * float(s)
    return math.sqrt(acc / len(samples))


def compute_audio_stats(samples: array.array, sample_rate: int, chunk_ms: int = 100) -> dict[str, Any]:
    n = len(samples)
    if n == 0:
        return {
            "sampleRate": sample_rate,
            "numSamples": 0,
            "durationMs": 0.0,
            "rmsDbfs": -120.0,
            "peakDbfs": -120.0,
            "clippedSamples": 0,
            "zeroChunkRatio": 1.0,
        }
    full_scale = 32767.0
    peak = max(abs(s) for s in samples)
    rms_val = _rms(samples)
    clipped = sum(1 for s in samples if s >= 32767 or s <= -32768)
    chunk_len = max(1, int(sample_rate * chunk_ms / 1000))
    total_chunks = 0
    zero_chunks = 0
    for i in range(0, n, chunk_len):
        c = samples[i:i + chunk_len]
        total_chunks += 1
        if all(x == 0 for x in c):
            zero_chunks += 1
    rms_dbfs = 20.0 * math.log10(rms_val / full_scale) if rms_val > 0 else -120.0
    peak_dbfs = 20.0 * math.log10(peak / full_scale) if peak > 0 else -120.0
    return {
        "sampleRate": sample_rate,
        "numSamples": n,
        "durationMs": round(n * 1000.0 / sample_rate, 1),
        "rmsDbfs": round(rms_dbfs, 2),
        "peakDbfs": round(peak_dbfs, 2),
        "clippedSamples": clipped,
        "zeroChunkRatio": round(zero_chunks / max(1, total_chunks), 4),
    }


def _peak_normalize(samples: array.array, target_peak_dbfs: float) -> array.array:
    peak = max((abs(s) for s in samples), default=0)
    if peak == 0:
        return array.array("h", samples)
    target_amp = 32767.0 * (10.0 ** (target_peak_dbfs / 20.0))
    gain = target_amp / float(peak)
    out = array.array("h", (max(-32768, min(32767, int(round(s * gain)))) for s in samples))
    return out


def _synth_to_48k_mono(text: str, out_wav: pathlib.Path, rate: int = DEFAULT_RATE, voice: str = DEFAULT_VOICE) -> None:
    with tempfile.TemporaryDirectory() as td:
        aiff = pathlib.Path(td) / "speech.aiff"
        subprocess.run(
            [SAY_BIN, "-v", voice, "-r", str(rate), "-o", str(aiff), text],
            check=True, capture_output=True, timeout=45,
        )
        subprocess.run(
            [
                FFMPEG_BIN, "-y", "-hide_banner", "-loglevel", "error",
                "-i", str(aiff),
                "-ar", "48000", "-ac", "1", "-c:a", "pcm_s16le",
                str(out_wav),
            ],
            check=True, capture_output=True, timeout=45,
        )


def _generate_pink_noise_48k(num_samples: int, out_wav: pathlib.Path, seed: int) -> array.array:
    dur_s = max(0.5, (num_samples / 48000.0) + 0.5)
    # Try deterministic seed first; fall back if ffmpeg build rejects seed option.
    cmd_seeded = [
        FFMPEG_BIN, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi",
        "-i", f"anoisesrc=color=pink:amplitude=0.5:sample_rate=48000:duration={dur_s:.3f}:seed={seed}",
        "-ar", "48000", "-ac", "1", "-c:a", "pcm_s16le",
        str(out_wav),
    ]
    res = subprocess.run(cmd_seeded, capture_output=True, text=True, timeout=30)
    if res.returncode != 0:
        cmd_plain = [
            FFMPEG_BIN, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi",
            "-i", f"anoisesrc=color=pink:amplitude=0.5:sample_rate=48000:duration={dur_s:.3f}",
            "-ar", "48000", "-ac", "1", "-c:a", "pcm_s16le",
            str(out_wav),
        ]
        subprocess.run(cmd_plain, check=True, capture_output=True, timeout=30)
    noise, sr = _read_wav_int16(out_wav)
    assert sr == 48000
    if len(noise) < num_samples:
        noise.extend([0] * (num_samples - len(noise)))
    return noise[:num_samples]


def _resample_48k_to_16k(wav_48k: pathlib.Path, wav_16k: pathlib.Path) -> None:
    subprocess.run(
        [
            FFMPEG_BIN, "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(wav_48k),
            "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le",
            str(wav_16k),
        ],
        check=True, capture_output=True, timeout=30,
    )


def _pad_silence(samples: array.array, sample_rate: int, pad_ms: int = PAD_MS) -> array.array:
    pad_len = int(sample_rate * pad_ms / 1000)
    pad = array.array("h", [0] * pad_len)
    out = array.array("h")
    out.extend(pad)
    out.extend(samples)
    out.extend(pad)
    return out


def _trim_silence(samples: array.array, threshold: int = 12) -> array.array:
    first = 0
    last = len(samples)
    while first < last and abs(samples[first]) <= threshold:
        first += 1
    while last > first and abs(samples[last - 1]) <= threshold:
        last -= 1
    return samples[first:last] if first < last else samples


def build_fixtures(out_dir: pathlib.Path = OUT_DIR, voice: str = DEFAULT_VOICE) -> dict[str, Any]:
    out_dir.mkdir(parents=True, exist_ok=True)
    # Remove any stale files inside fixtures dir only if regenerated
    manifest_entries: list[dict[str, Any]] = []
    total_bytes = 0

    with tempfile.TemporaryDirectory() as td:
        tmp = pathlib.Path(td)
        for item in CORPUS:
            fid = item["id"]
            kind = item["kind"]
            wav_48k = out_dir / f"{fid}_48k.wav"
            wav_16k = out_dir / f"{fid}_16k.wav"
            actual_snr_db: float | None = None

            if kind == "silence":
                n48 = int(48000 * item["duration_ms"] / 1000)
                s48 = array.array("h", [0] * n48)
                _write_wav_int16(wav_48k, s48, 48000)
                _resample_48k_to_16k(wav_48k, wav_16k)
            elif kind == "speech":
                raw_wav = tmp / f"{fid}_raw48.wav"
                _synth_to_48k_mono(item["text"], raw_wav, rate=item.get("rate", DEFAULT_RATE), voice=voice)
                s_raw, _ = _read_wav_int16(raw_wav)
                s_trim = _trim_silence(s_raw)
                s_norm = _peak_normalize(s_trim, item.get("target_peak_dbfs", -6.0))
                s_padded = _pad_silence(s_norm, 48000, PAD_MS)
                _write_wav_int16(wav_48k, s_padded, 48000)
                _resample_48k_to_16k(wav_48k, wav_16k)
            elif kind == "noise_mix":
                raw_wav = tmp / f"{fid}_raw48.wav"
                noise_wav = tmp / f"{fid}_pink48.wav"
                _synth_to_48k_mono(item["text"], raw_wav, rate=item.get("rate", DEFAULT_RATE), voice=voice)
                s_raw, _ = _read_wav_int16(raw_wav)
                s_trim = _trim_silence(s_raw)
                speech_rms = _rms(s_trim)
                s_padded = _pad_silence(s_trim, 48000, PAD_MS)
                noise = _generate_pink_noise_48k(len(s_padded), noise_wav, seed=item["noise_seed"])
                noise_rms = _rms(noise)
                target_snr = float(item["snr_db"])
                target_noise_rms = speech_rms / (10.0 ** (target_snr / 20.0))
                n_gain = target_noise_rms / noise_rms if noise_rms > 0 else 0.0
                # Mix in float to prevent intermediate clipping and preserve exact SNR.
                mixed_f = [float(s_padded[i]) + float(noise[i]) * n_gain for i in range(len(s_padded))]
                scaled_noise_rms = _rms(array.array("h", (max(-32768, min(32767, int(round(noise[i] * n_gain)))) for i in range(len(noise)))))
                if scaled_noise_rms > 0 and speech_rms > 0:
                    actual_snr_db = round(20.0 * math.log10(speech_rms / scaled_noise_rms), 2)
                peak_f = max((abs(v) for v in mixed_f), default=0.0)
                target_peak_amp = 32767.0 * (10.0 ** (item.get("target_peak_dbfs", -6.0) / 20.0))
                scale = (target_peak_amp / peak_f) if peak_f > 0 else 1.0
                s_final = array.array("h", (max(-32768, min(32767, int(round(v * scale)))) for v in mixed_f))
                _write_wav_int16(wav_48k, s_final, 48000)
                _resample_48k_to_16k(wav_48k, wav_16k)
            else:
                raise ValueError(f"Unknown fixture kind: {kind}")

            s48_out, _ = _read_wav_int16(wav_48k)
            s16_out, _ = _read_wav_int16(wav_16k)
            st48 = compute_audio_stats(s48_out, 48000)
            st16 = compute_audio_stats(s16_out, 16000)
            b48 = wav_48k.stat().st_size
            b16 = wav_16k.stat().st_size
            total_bytes += b48 + b16

            entry: dict[str, Any] = {
                "id": fid,
                "group": item["group"],
                "kind": kind,
                "text": item["text"],
                "expected": item["expected"],
                "wav48k": str(wav_48k.relative_to(ROOT)),
                "wav16k": str(wav_16k.relative_to(ROOT)),
                "bytes48k": b48,
                "bytes16k": b16,
                "stats48k": st48,
                "stats16k": st16,
            }
            if "target_peak_dbfs" in item:
                entry["targetPeakDbfs"] = item["target_peak_dbfs"]
            if "snr_db" in item:
                entry["targetSnrDb"] = item["snr_db"]
                entry["actualSnrDb"] = actual_snr_db
            if "burst_gap_ms" in item:
                entry["burstGapMs"] = item["burst_gap_ms"]
            manifest_entries.append(entry)

    manifest = {
        "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "voice": voice,
        "padMs": PAD_MS,
        "fixtureCount": len(manifest_entries),
        "wavFileCount": len(manifest_entries) * 2,
        "totalBytes": total_bytes,
        "fixtures": manifest_entries,
    }
    manifest_path = out_dir / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return manifest


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate V1-V10 voice loopback WAV fixtures")
    ap.add_argument("--out-dir", type=pathlib.Path, default=OUT_DIR)
    ap.add_argument("--voice", default=DEFAULT_VOICE)
    args = ap.parse_args()

    manifest = build_fixtures(args.out_dir, voice=args.voice)
    summary = {
        "ok": True,
        "manifest": str((args.out_dir / "manifest.json").relative_to(ROOT)),
        "fixtureCount": manifest["fixtureCount"],
        "wavFileCount": manifest["wavFileCount"],
        "totalBytes": manifest["totalBytes"],
        "fixtures": [
            {
                "id": f["id"],
                "durationMs": f["stats48k"]["durationMs"],
                "peakDbfs16k": f["stats16k"]["peakDbfs"],
                "rmsDbfs16k": f["stats16k"]["rmsDbfs"],
                "clipped16k": f["stats16k"]["clippedSamples"],
                **({"snrDb": f["actualSnrDb"]} if "actualSnrDb" in f else {}),
            }
            for f in manifest["fixtures"]
        ],
    }
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
