#!/usr/bin/env python3
"""Make a copy of Canoe's ABL (boot_a.efi) that loads `recovery` as `boot`.

Usage: abl-boot-from-recovery.py IN.efi OUT.efi

Why: ABL is what sets up KeyMint (root of trust, boot state, versions) on
each boot, and Canoe's BDS hooks those calls the same way for every managed
ABL file. Linux booted through ABL therefore gets a working KeyMint, which
the fingerprint stack needs. Android keeps boot_a; the copy boots
recovery_a (Mu-Silicium without TzDxe) instead. ABL's own recovery mode
cannot do this: it always takes the kernel from boot_a ("Booting into
Recovery Mode via Boot").

How: every partition name appears once in ABL, as ASCII and as UTF-16.
The ADRP+ADD pairs that load "boot" on the image-loading path are
rewritten to load "recovery" in the same encoding (v2: an explicit list of
15 of the 28 references). Slot handling keeps "boot": slot table, slot
GUID check, current slot suffix, multi-slot checks and superfastboot read
slot state (priority, retries, type GUID) from boot_<slot>; v1 renamed
those too and ABL crashed to MemoryDump before jumping (2026-12-13).
ADRP/ADD immediates are PC-relative and not in .reloc. The .gm2p and
.tzmap sidecars of boot_a.efi stay valid for the copy (BDS only logs the
tzmap's ABL digest).

Install the copy on the Canoe boot root as \\boot.efi (one of the fixed
names BDS treats as a managed ABL, so Mode 2 KeyMint hooks apply; boot_b.efi
would trip Canoe's slot check), with boot.efi.gm2p / boot.efi.tzmap copied
from boot_a.efi's.
"""
import hashlib
import struct
import sys

EXPECTED_REFS = 14  # per string, in ABL 2026-03-20 (Canoe 7.0.11 boot_a.efi)

# RVA of the ADD of each pair to rewrite (ABL 2026-03-20, sha256 9f3f72f1...).
RENAME = {
    "utf-16-le": {
        0x13E40, 0x13E68,  # normal-boot partition name (BootInfo)
        0x1437C, 0x143A4,  # same, second boot path
        0x15254, 0x1527C,  # LoadImageAndAuthVB2 name buffer (+ slot suffix)
    },
    "ascii": {
        0x7A40, 0x7A60, 0x7AA4,  # kernel partition chooser (boot/recovery csel)
        0x15B48, 0x15BA4,  # loaded-partition lookup after AvbSlotVerify
        0x15E9C,  # image lookup in the same function
        0x21FB4, 0x220C8,  # avb read helper: names starting "boot" are boot images
        0x24BF0,  # libavb "No such partition. Trying 'boot' instead."
    },
}
# Single instructions to replace: RVA -> (old, new). LoadImageAndAuthVB2
# requests boot (table index 0 at 0x6a198) and dtbo on a normal boot and
# recovery (index 3) only on recovery-mode paths; v2 lacked this, so the
# renamed lookup found no "recovery" among the loaded partitions and ABL
# fell back to fastboot (2026-12-13).
INSN = {
    0x15394: (0x2A1F03E1, 0x52800061),  # mov w1, wzr -> mov w1, #3 (request recovery)
}

# Kept as "boot" (slot handling etc.); listed so an unknown ABL is refused.
KEEP = {
    "utf-16-le": {0x58C4, 0x1462C, 0x1464C, 0x17B9C, 0x18A94, 0x32EFC, 0x4B138, 0x47D2C},
    "ascii": {0x2391C, 0x23CF4, 0x47FD4, 0x48144, 0x48428},
}


def sections(d):
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    assert d[pe:pe + 4] == b"PE\0\0", "not a PE file"
    nsec = struct.unpack_from("<H", d, pe + 6)[0]
    opt = struct.unpack_from("<H", d, pe + 20)[0]
    out = []
    for i in range(nsec):
        o = pe + 24 + opt + i * 40
        name = d[o:o + 8].rstrip(b"\0").decode()
        vsz, va, rsz, rp = struct.unpack_from("<IIII", d, o + 8)
        out.append((name, va, vsz, rp, rsz))
    return out


def off2rva(secs, x):
    for _, va, _, rp, rsz in secs:
        if rp <= x < rp + rsz:
            return va + x - rp
    raise ValueError(hex(x))


def find_unique(d, s):
    hits = []
    i = d.find(s)
    while i >= 0:
        if i == 0 or d[i - (2 if s[1:2] == b"\0" else 1):i].strip(b"\0") == b"":
            hits.append(i)
        i = d.find(s, i + 1)
    if len(hits) != 1:
        raise SystemExit(f"{s!r}: expected one standalone copy, found {len(hits)}")
    return hits[0]


def sx(v, bits):
    return v - (1 << bits) if v & (1 << (bits - 1)) else v


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    d = bytearray(open(sys.argv[1], "rb").read())
    secs = sections(d)
    text = [s for s in secs if s[0] == ".text"][0]
    pairs = []
    for enc, term in (("ascii", b"\0"), ("utf-16-le", b"\0\0")):
        src = find_unique(d, "boot".encode(enc) + term)
        dst = find_unique(d, "recovery".encode(enc) + term)
        pairs.append((enc, off2rva(secs, src), off2rva(secs, dst)))

    _, _, _, rp, rsz = text
    patched = {enc: 0 for enc, _, _ in pairs}
    found = {enc: set() for enc, _, _ in pairs}
    for i in range(rp, rp + rsz - 4, 4):
        ins = struct.unpack_from("<I", d, i)[0]
        if ins & 0x9F000000 != 0x90000000:  # ADRP
            continue
        rd = ins & 31
        imm = sx(((ins >> 29) & 3) | (((ins >> 5) & 0x7FFFF) << 2), 21)
        pc = off2rva(secs, i)
        page = (pc & ~0xFFF) + (imm << 12)
        for j in range(1, 6):
            k = i + 4 * j
            add = struct.unpack_from("<I", d, k)[0]
            # ADD Xd, Xn(=rd), #imm12 (64-bit, no shift)
            if add & 0xFFC00000 != 0x91000000 or ((add >> 5) & 31) != rd:
                continue
            target = page + ((add >> 10) & 0xFFF)
            for enc, src, dst in pairs:
                if target != src:
                    continue
                site = off2rva(secs, k)
                found[enc].add(site)
                if site not in RENAME[enc]:
                    continue
                new_imm = ((dst & ~0xFFF) - (pc & ~0xFFF)) >> 12
                assert -(1 << 20) <= new_imm < (1 << 20)
                new_imm &= (1 << 21) - 1
                ins2 = (ins & 0x9F00001F) | ((new_imm & 3) << 29) | ((new_imm >> 2) << 5)
                add2 = (add & ~(0xFFF << 10)) | ((dst & 0xFFF) << 10)
                struct.pack_into("<I", d, i, ins2)
                struct.pack_into("<I", d, k, add2)
                patched[enc] += 1
            break
    for rva, (old, new) in INSN.items():
        off = rva - text[1] + text[3]
        if struct.unpack_from("<I", d, off)[0] != old:
            raise SystemExit(f"{rva:#x}: unexpected instruction, refusing to write")
        struct.pack_into("<I", d, off, new)
        print(f"{rva:#x}: {old:#010x} -> {new:#010x}")
    for enc, n in patched.items():
        print(f"{enc}: {n} of {len(found[enc])} references repointed")
        if found[enc] != RENAME[enc] | KEEP[enc] or len(found[enc]) != EXPECTED_REFS:
            raise SystemExit(f"{enc}: references differ from the known ABL, refusing to write")
        if n != len(RENAME[enc]):
            raise SystemExit(f"{enc}: patched {n}, expected {len(RENAME[enc])}")
    open(sys.argv[2], "wb").write(d)
    print("in ", hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())
    print("out", hashlib.sha256(d).hexdigest())


if __name__ == "__main__":
    main()
