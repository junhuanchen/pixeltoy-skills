#!/usr/bin/env python3
"""Create a small SF2 containing only selected bank/program presets.

This intentionally preserves the selected presets' complete generator and
modulator graphs. It is meant for building per-album banks from a known-good
desktop SoundFont, not for editing SoundFonts interactively.
"""

from __future__ import annotations

import argparse
import struct
from dataclasses import dataclass
from pathlib import Path


GEN_INSTRUMENT = 41
GEN_KEY_RANGE = 43
GEN_SAMPLE_ID = 53


@dataclass(frozen=True)
class Chunk:
    ident: bytes
    payload: bytes


def chunks(data: bytes) -> list[Chunk]:
    result: list[Chunk] = []
    position = 0
    while position + 8 <= len(data):
        ident = data[position : position + 4]
        size = struct.unpack_from("<I", data, position + 4)[0]
        start = position + 8
        end = start + size
        if end > len(data):
            raise ValueError(f"truncated {ident!r} chunk")
        result.append(Chunk(ident, data[start:end]))
        position = end + (size & 1)
    if position != len(data):
        raise ValueError("invalid RIFF chunk alignment")
    return result


def pack_chunk(ident: bytes, payload: bytes) -> bytes:
    padding = b"\0" if len(payload) & 1 else b""
    return ident + struct.pack("<I", len(payload)) + payload + padding


def pack_list(kind: bytes, children: list[Chunk]) -> bytes:
    return pack_chunk(b"LIST", kind + b"".join(pack_chunk(c.ident, c.payload) for c in children))


def records(payload: bytes, size: int, name: str) -> list[bytes]:
    if len(payload) % size:
        raise ValueError(f"invalid {name} table size")
    return [payload[i : i + size] for i in range(0, len(payload), size)]


def c_string(raw: bytes) -> str:
    return raw.split(b"\0", 1)[0].decode("latin1", "replace")


def parse_selector(value: str) -> tuple[int, int]:
    try:
        bank_text, program_text = value.split(":", 1)
        bank, program = int(bank_text), int(program_text)
    except ValueError as error:
        raise argparse.ArgumentTypeError("preset must be BANK:PROGRAM") from error
    if not 0 <= bank <= 128 or not 0 <= program <= 127:
        raise argparse.ArgumentTypeError("bank must be 0..128 and program 0..127")
    return bank, program


def parse_key_selector(value: str) -> tuple[tuple[int, int], set[int]]:
    try:
        bank_text, program_text, keys_text = value.split(":", 2)
        selector = parse_selector(f"{bank_text}:{program_text}")
        selected: set[int] = set()
        for part in keys_text.split(","):
            bounds = part.split("-", 1)
            low = int(bounds[0])
            high = int(bounds[-1])
            if not 0 <= low <= high <= 127:
                raise ValueError
            selected.update(range(low, high + 1))
    except (ValueError, argparse.ArgumentTypeError) as error:
        raise argparse.ArgumentTypeError(
            "keys must be BANK:PROGRAM:NOTE[-NOTE][,NOTE...]"
        ) from error
    return selector, selected


def generator_value(items: list[bytes], operator: int) -> int | None:
    for raw in items:
        op, amount = struct.unpack("<HH", raw)
        if op == operator:
            return amount
    return None


def keys_in_zone(items: list[bytes], requested: set[int]) -> set[int]:
    amount = generator_value(items, GEN_KEY_RANGE)
    if amount is None:
        return requested
    low, high = amount & 0xff, amount >> 8
    return {key for key in requested if low <= key <= high}


def table_map(pdta: bytes) -> dict[bytes, bytes]:
    return {chunk.ident: chunk.payload for chunk in chunks(pdta)}


def remap_generator(raw: bytes, operator: int, mapping: dict[int, int]) -> bytes:
    op, amount = struct.unpack("<HH", raw)
    if op == operator:
        if amount not in mapping:
            raise ValueError(f"generator references missing index {amount}")
        amount = mapping[amount]
    return struct.pack("<HH", op, amount)


def trim(source: bytes, wanted_keys: dict[tuple[int, int], set[int]]) -> tuple[bytes, list[str]]:
    wanted = set(wanted_keys)
    if source[:4] != b"RIFF" or source[8:12] != b"sfbk":
        raise ValueError("not an SF2 RIFF bank")
    top = chunks(source[12:])
    lists: dict[bytes, list[Chunk]] = {}
    for chunk in top:
        if chunk.ident == b"LIST" and len(chunk.payload) >= 4:
            lists[chunk.payload[:4]] = chunks(chunk.payload[4:])
    if not {b"INFO", b"sdta", b"pdta"} <= lists.keys():
        raise ValueError("SF2 is missing INFO, sdta, or pdta")
    pdta = {item.ident: item.payload for item in lists[b"pdta"]}
    required = {b"phdr", b"pbag", b"pmod", b"pgen", b"inst", b"ibag", b"imod", b"igen", b"shdr"}
    if not required <= pdta.keys():
        raise ValueError("incomplete SF2 hydra tables")

    phdr = records(pdta[b"phdr"], 38, "phdr")
    pbag = records(pdta[b"pbag"], 4, "pbag")
    pmod = records(pdta[b"pmod"], 10, "pmod")
    pgen = records(pdta[b"pgen"], 4, "pgen")
    inst = records(pdta[b"inst"], 22, "inst")
    ibag = records(pdta[b"ibag"], 4, "ibag")
    imod = records(pdta[b"imod"], 10, "imod")
    igen = records(pdta[b"igen"], 4, "igen")
    shdr = records(pdta[b"shdr"], 46, "shdr")
    if min(len(phdr), len(inst), len(shdr)) < 2:
        raise ValueError("SF2 terminal records are missing")

    preset_indices = []
    selected_names = []
    for index, raw in enumerate(phdr[:-1]):
        program, bank = struct.unpack_from("<HH", raw, 20)
        if (bank, program) in wanted:
            preset_indices.append(index)
            selected_names.append(f"{bank}:{program} {c_string(raw[:20])}")
    found = {(struct.unpack_from("<H", phdr[i], 22)[0], struct.unpack_from("<H", phdr[i], 20)[0]) for i in preset_indices}
    missing = wanted - found
    if missing:
        raise ValueError("presets not found: " + ", ".join(f"{b}:{p}" for b, p in sorted(missing)))

    instrument_indices: set[int] = set()
    instrument_keys: dict[int, set[int]] = {}
    for pi in preset_indices:
        program, bank = struct.unpack_from("<HH", phdr[pi], 20)
        requested = wanted_keys[(bank, program)]
        first = struct.unpack_from("<H", phdr[pi], 24)[0]
        last = struct.unpack_from("<H", phdr[pi + 1], 24)[0]
        for bi in range(first, last):
            gs = struct.unpack_from("<H", pbag[bi], 0)[0]
            ge = struct.unpack_from("<H", pbag[bi + 1], 0)[0]
            zone = pgen[gs:ge]
            amount = generator_value(zone, GEN_INSTRUMENT)
            matching = keys_in_zone(zone, requested)
            if amount is not None and matching:
                instrument_indices.add(amount)
                instrument_keys.setdefault(amount, set()).update(matching)

    sample_indices: set[int] = set()
    for ii in instrument_indices:
        first = struct.unpack_from("<H", inst[ii], 20)[0]
        last = struct.unpack_from("<H", inst[ii + 1], 20)[0]
        for bi in range(first, last):
            gs = struct.unpack_from("<H", ibag[bi], 0)[0]
            ge = struct.unpack_from("<H", ibag[bi + 1], 0)[0]
            zone = igen[gs:ge]
            amount = generator_value(zone, GEN_SAMPLE_ID)
            if amount is not None and keys_in_zone(zone, instrument_keys[ii]):
                sample_indices.add(amount)
    # Preserve stereo partners even when only one side is referenced directly.
    pending = list(sample_indices)
    while pending:
        si = pending.pop()
        link, sample_type = struct.unpack_from("<HH", shdr[si], 42)
        if sample_type & 0x06 and link < len(shdr) - 1 and link not in sample_indices:
            sample_indices.add(link)
            pending.append(link)

    instrument_order = sorted(instrument_indices)
    sample_order = sorted(sample_indices)
    instrument_map = {old: new for new, old in enumerate(instrument_order)}
    sample_map = {old: new for new, old in enumerate(sample_order)}

    new_pbag: list[bytes] = []
    new_pmod: list[bytes] = []
    new_pgen: list[bytes] = []
    new_phdr: list[bytes] = []
    for pi in preset_indices:
        raw = bytearray(phdr[pi])
        struct.pack_into("<H", raw, 24, len(new_pbag))
        new_phdr.append(bytes(raw))
        first = struct.unpack_from("<H", phdr[pi], 24)[0]
        last = struct.unpack_from("<H", phdr[pi + 1], 24)[0]
        for bi in range(first, last):
            old_gs = struct.unpack_from("<H", pbag[bi], 0)[0]
            old_ge = struct.unpack_from("<H", pbag[bi + 1], 0)[0]
            old_ms = struct.unpack_from("<H", pbag[bi], 2)[0]
            old_me = struct.unpack_from("<H", pbag[bi + 1], 2)[0]
            zone = pgen[old_gs:old_ge]
            instrument_id = generator_value(zone, GEN_INSTRUMENT)
            if instrument_id is not None and instrument_id not in instrument_map:
                continue
            new_pbag.append(struct.pack("<HH", len(new_pgen), len(new_pmod)))
            new_pgen.extend(remap_generator(g, GEN_INSTRUMENT, instrument_map) for g in pgen[old_gs:old_ge])
            new_pmod.extend(pmod[old_ms:old_me])
    terminal = bytearray(phdr[-1])
    terminal[:20] = b"EOP" + b"\0" * 17
    struct.pack_into("<H", terminal, 24, len(new_pbag))
    new_phdr.append(bytes(terminal))
    new_pbag.append(struct.pack("<HH", len(new_pgen), len(new_pmod)))

    new_ibag: list[bytes] = []
    new_imod: list[bytes] = []
    new_igen: list[bytes] = []
    new_inst: list[bytes] = []
    for ii in instrument_order:
        raw = bytearray(inst[ii])
        struct.pack_into("<H", raw, 20, len(new_ibag))
        new_inst.append(bytes(raw))
        first = struct.unpack_from("<H", inst[ii], 20)[0]
        last = struct.unpack_from("<H", inst[ii + 1], 20)[0]
        for bi in range(first, last):
            old_gs = struct.unpack_from("<H", ibag[bi], 0)[0]
            old_ge = struct.unpack_from("<H", ibag[bi + 1], 0)[0]
            old_ms = struct.unpack_from("<H", ibag[bi], 2)[0]
            old_me = struct.unpack_from("<H", ibag[bi + 1], 2)[0]
            zone = igen[old_gs:old_ge]
            sample_id = generator_value(zone, GEN_SAMPLE_ID)
            # Keep global zones; discard local sample zones outside the album's
            # actual note range before remapping their sample references.
            if sample_id is not None and not keys_in_zone(zone, instrument_keys[ii]):
                continue
            new_ibag.append(struct.pack("<HH", len(new_igen), len(new_imod)))
            new_igen.extend(remap_generator(g, GEN_SAMPLE_ID, sample_map) for g in igen[old_gs:old_ge])
            new_imod.extend(imod[old_ms:old_me])
    terminal = bytearray(inst[-1])
    terminal[:20] = b"EOI" + b"\0" * 17
    struct.pack_into("<H", terminal, 20, len(new_ibag))
    new_inst.append(bytes(terminal))
    new_ibag.append(struct.pack("<HH", len(new_igen), len(new_imod)))

    sdta = {item.ident: item.payload for item in lists[b"sdta"]}
    if b"smpl" not in sdta:
        raise ValueError("compressed SF3 samples are not supported")
    original_samples = sdta[b"smpl"]
    new_sample_data = bytearray()
    new_shdr: list[bytes] = []
    for si in sample_order:
        raw = bytearray(shdr[si])
        start, end, loop_start, loop_end = struct.unpack_from("<IIII", raw, 20)
        segment = original_samples[start * 2 : end * 2]
        new_start = len(new_sample_data) // 2
        new_sample_data.extend(segment)
        new_end = len(new_sample_data) // 2
        struct.pack_into("<IIII", raw, 20, new_start, new_end,
                         new_start + loop_start - start, new_start + loop_end - start)
        link, sample_type = struct.unpack_from("<HH", raw, 42)
        if sample_type & 0x06 and link in sample_map:
            struct.pack_into("<H", raw, 42, sample_map[link])
        new_shdr.append(bytes(raw))
        new_sample_data.extend(b"\0" * (46 * 2))
    terminal = bytearray(shdr[-1])
    terminal[:20] = b"EOS" + b"\0" * 17
    end_point = len(new_sample_data) // 2
    struct.pack_into("<IIII", terminal, 20, end_point, end_point, end_point, end_point)
    struct.pack_into("<H", terminal, 42, 0)
    new_shdr.append(bytes(terminal))

    hydra = [
        Chunk(b"phdr", b"".join(new_phdr)), Chunk(b"pbag", b"".join(new_pbag)),
        Chunk(b"pmod", b"".join(new_pmod)), Chunk(b"pgen", b"".join(new_pgen)),
        Chunk(b"inst", b"".join(new_inst)), Chunk(b"ibag", b"".join(new_ibag)),
        Chunk(b"imod", b"".join(new_imod)), Chunk(b"igen", b"".join(new_igen)),
        Chunk(b"shdr", b"".join(new_shdr)),
    ]
    body = b"sfbk" + pack_list(b"INFO", lists[b"INFO"]) + \
        pack_list(b"sdta", [Chunk(b"smpl", bytes(new_sample_data))]) + \
        pack_list(b"pdta", hydra)
    return b"RIFF" + struct.pack("<I", len(body)) + body, selected_names


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--preset", action="append", type=parse_selector, required=True,
                        help="preset as BANK:PROGRAM; repeat as needed")
    parser.add_argument("--keys", action="append", type=parse_key_selector, default=[],
                        help="limit a preset to used notes, e.g. 128:0:36,38,42,44,46")
    args = parser.parse_args()
    wanted_keys = {selector: set(range(128)) for selector in args.preset}
    for selector, selected in args.keys:
        if selector not in wanted_keys:
            parser.error(f"--keys {selector[0]}:{selector[1]} has no matching --preset")
        wanted_keys[selector] = selected
    output, names = trim(args.source.read_bytes(), wanted_keys)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(output)
    print(f"wrote {args.output}: {len(output)} bytes")
    for name in names:
        print(f"  {name}")


if __name__ == "__main__":
    main()
