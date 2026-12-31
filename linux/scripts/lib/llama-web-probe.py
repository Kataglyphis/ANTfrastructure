#!/usr/bin/env python3
"""Write a tiny GGUF chat model that answers each letter with the next one. See docs/web-ai-runtimes.md#llamacpp"""

from __future__ import annotations

import argparse
import random
import struct
import sys
from collections.abc import Callable
from pathlib import Path
from typing import Any

LETTERS = "abcdefghijklmnopqrstuvwxyz"
WIDTH, HEADS, HIDDEN, CONTEXT, ALIGNMENT = 32, 2, 32, 128, 32
TOKENS = ["<unk>", "<s>", "</s>", *(f"<0x{byte:02X}>" for byte in range(256)), *LETTERS]
# GGUF's own numbers: a token that is unknown, control, a raw byte or plain text.
TYPES = [2, 3, 3, *([6] * 256), *([1] * len(LETTERS))]
FIRST_LETTER = len(TOKENS) - len(LETTERS)
UINT32, INT32, FLOAT32, BOOL, STRING, ARRAY = 4, 5, 6, 7, 8, 9
Rows = list[list[float]]


def text(value: str) -> bytes:
    data = value.encode()
    return struct.pack("<Q", len(data)) + data


PACK: dict[int, Callable[[Any], bytes]] = {UINT32: lambda v: struct.pack("<I", v), INT32: lambda v: struct.pack("<i", v), FLOAT32: lambda v: struct.pack("<f", v),
        BOOL: lambda v: struct.pack("<?", v), STRING: text}


def entry(key: str, kind: int, value: object) -> bytes:
    if isinstance(value, list):
        return text(key) + struct.pack("<IIQ", ARRAY, kind, len(value)) + b"".join(PACK[kind](item) for item in value)
    return text(key) + struct.pack("<I", kind) + PACK[kind](value)


def metadata() -> list[bytes]:
    return [
        entry("general.architecture", STRING, "llama"), entry("general.name", STRING, "next letter"),
        entry("llama.context_length", UINT32, CONTEXT), entry("llama.embedding_length", UINT32, WIDTH), entry("llama.block_count", UINT32, 1),
        entry("llama.feed_forward_length", UINT32, HIDDEN), entry("llama.attention.head_count", UINT32, HEADS),
        entry("llama.attention.layer_norm_rms_epsilon", FLOAT32, 1e-5), entry("llama.rope.dimension_count", UINT32, WIDTH // HEADS),
        entry("tokenizer.ggml.model", STRING, "llama"), entry("tokenizer.ggml.tokens", STRING, TOKENS),
        entry("tokenizer.ggml.scores", FLOAT32, [0.0] * len(TOKENS)), entry("tokenizer.ggml.token_type", INT32, TYPES),
        entry("tokenizer.ggml.bos_token_id", UINT32, 1), entry("tokenizer.ggml.eos_token_id", UINT32, 2),
        entry("tokenizer.ggml.add_bos_token", BOOL, False), entry("tokenizer.ggml.add_space_prefix", BOOL, False)]


def one_hot(shift: int) -> Rows:
    """A row per token: the letter <shift> places before its own has a one."""
    rows = [[0.0] * WIDTH for _ in TOKENS]
    for index in range(len(LETTERS)):
        rows[FIRST_LETTER + index][(index - shift) % len(LETTERS)] = 1.0
    return rows


def tensors() -> dict[str, Rows]:
    """The block computes on noise, and its two last matrices are zero, so the letters pass it unchanged."""
    noise = random.Random(1)
    def dense(rows: int) -> Rows:
        return [[noise.uniform(-1, 1) for _ in range(WIDTH)] for _ in range(rows)]
    def zero() -> Rows:
        return [[0.0] * WIDTH for _ in range(WIDTH)]
    ones = [[1.0] * WIDTH]
    return {"token_embd.weight": one_hot(0), "output_norm.weight": ones, "output.weight": one_hot(1),
            "blk.0.attn_norm.weight": ones, "blk.0.attn_q.weight": dense(WIDTH), "blk.0.attn_k.weight": dense(WIDTH),
            "blk.0.attn_v.weight": dense(WIDTH), "blk.0.attn_output.weight": zero(), "blk.0.ffn_norm.weight": ones,
            "blk.0.ffn_gate.weight": dense(HIDDEN), "blk.0.ffn_up.weight": dense(HIDDEN), "blk.0.ffn_down.weight": zero()}


def padded(data: bytes) -> bytes:
    return data + b"\0" * (-len(data) % ALIGNMENT)


def model() -> bytes:
    facts, infos, blobs, offset = metadata(), [], [], 0
    for name, rows in tensors().items():
        shape = [WIDTH] if len(rows) == 1 else [WIDTH, len(rows)]
        infos.append(text(name) + struct.pack(f"<I{len(shape)}Q", len(shape), *shape) + struct.pack("<IQ", 0, offset))
        blobs.append(padded(b"".join(struct.pack(f"<{WIDTH}f", *row) for row in rows)))
        offset += len(blobs[-1])
    head = b"GGUF" + struct.pack("<IQQ", 3, len(infos), len(facts)) + b"".join(facts) + b"".join(infos)
    return padded(head) + b"".join(blobs)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path, help="the .gguf file to write")
    args = parser.parse_args(argv)
    args.out.write_bytes(model())
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
