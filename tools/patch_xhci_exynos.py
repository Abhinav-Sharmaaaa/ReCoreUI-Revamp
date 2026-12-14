#!/usr/bin/env python3
"""
patch_xhci_exynos.py - work around a kernel panic when the A14 5G enters USB host mode.

Problem: xhci-exynos.ko (inside vendor_boot.img) logs "failed to get phy" (the SoC is USB 2.0 only,
the DT has no usb3-phy) and then follows an unguarded pointer chain at xhci_exynos_probe+0x780..0x7d4,
which dereferences NULL (oops at +0x79c). Plugging in any USB host device (e.g. USB-C earphones) panics.

Fix: replace the first instruction of that block (+0x780, "ldr x10,[sp,#0x10]") with "b +0x7d8", so the
block (it only ORs bit 1 into a flag word for each HCD) is skipped. The code after +0x7d8 reloads what it
needs, so nothing else changes.

Only the one 8 MB LZ4 block that holds the patched bytes is re-encoded; everything else is copied as-is.
Stdlib only. Uses the optional 'lz4' module for better compression, otherwise stores that block as literals.

Usage:  patch_xhci_exynos.py IN_vendor_boot.img [OUT_vendor_boot.img]   (OUT defaults to in-place)
Exit:   0 patched or already patched, 3 module/bytes not recognised (image left untouched), 1 other error
"""
import struct, sys

PATCH_REL = 0x780            # first instruction of the unguarded block, relative to xhci_exynos_probe
CONT_REL = 0x7D8             # first instruction after the block
OLD_FIRST = 0xF9400BEA       # ldr x10, [sp, #0x10]
OLD_FAULT_REL, OLD_FAULT = 0x79C, 0xF9400108   # ldr x8, [x8]   (the instruction that faults)
NEW_FIRST = 0x14000000 | ((CONT_REL - PATCH_REL) >> 2)   # b +0x58
BLK = 8 << 20                # legacy LZ4 block size


def lz4_decode_block(b):
    out = bytearray(); i = 0; n = len(b)
    while i < n:
        t = b[i]; i += 1
        ll = t >> 4
        if ll == 15:
            while True:
                x = b[i]; i += 1; ll += x
                if x != 255: break
        out += b[i:i + ll]; i += ll
        if i >= n: break
        off = b[i] | (b[i + 1] << 8); i += 2
        ml = t & 15
        if ml == 15:
            while True:
                x = b[i]; i += 1; ml += x
                if x != 255: break
        ml += 4
        s = len(out) - off
        if off >= ml: out += out[s:s + ml]
        else:
            for k in range(ml): out.append(out[s + k])
    return bytes(out)


def lz4_encode_block(data):
    try:
        import lz4.block
        return lz4.block.compress(data, mode='high_compression', compression=12, store_size=False)
    except ImportError:
        n = len(data); out = bytearray()
        if n >= 15:
            out.append(0xF0); r = n - 15
            while r >= 255: out.append(255); r -= 255
            out.append(r)
        else: out.append(n << 4)
        return bytes(out + data)


def split_legacy(raw):
    if raw[:4] != b'\x02\x21\x4c\x18': raise ValueError('ramdisk fragment is not legacy LZ4')
    blocks = []; p = 4
    while p + 4 <= len(raw):
        n = struct.unpack_from('<I', raw, p)[0]; p += 4
        blocks.append(raw[p:p + n]); p += n
    return blocks


def cpio_find(data, wanted):
    p = 0
    while p + 110 <= len(data) and data[p:p + 6] == b'070701':
        try: f = [int(data[p + 6 + 8 * k:p + 14 + 8 * k], 16) for k in range(13)]
        except ValueError: return None
        fs, nsz = f[6], f[11]
        name = data[p + 110:p + 110 + nsz - 1].decode(errors='replace')
        p = (p + 110 + nsz + 3) & ~3
        if name == 'TRAILER!!!': return None
        if name.endswith(wanted): return p, fs
        p = (p + fs + 3) & ~3
    return None


def probe_file_offset(ko, base):
    """File offset of xhci_exynos_probe inside an ELF64 .ko (stdlib ELF parse)."""
    shoff = struct.unpack_from('<Q', ko, 0x28)[0]
    shentsize, shnum = struct.unpack_from('<HH', ko, 0x3A)
    secs = [struct.unpack_from('<IIQQQQIIQQ', ko, shoff + i * shentsize) for i in range(shnum)]
    for (name, typ, flags, addr, off, size, link, info, align, entsize) in secs:
        if typ != 2: continue                      # SHT_SYMTAB
        stroff = secs[link][4]
        for k in range(size // 24):
            st_name, st_info, st_other, st_shndx, st_value, st_size = struct.unpack_from('<IBBHQQ', ko, off + k * 24)
            nm = ko[stroff + st_name:ko.index(b'\0', stroff + st_name)]
            if nm == b'xhci_exynos_probe':
                return secs[st_shndx][4] + st_value
    return None


def main():
    if len(sys.argv) < 2: print(__doc__); return 1
    src = sys.argv[1]; dst = sys.argv[2] if len(sys.argv) > 2 else src
    d = open(src, 'rb').read()
    if d[:8] != b'VNDRBOOT' or struct.unpack_from('<I', d, 8)[0] != 4:
        print('not a vendor_boot v4 image'); return 1
    page = struct.unpack_from('<I', d, 12)[0]; rsz = struct.unpack_from('<I', d, 24)[0]
    hdr, dtbsz = struct.unpack_from('<II', d, 2096)
    tsz, tnum, tesz, bcsz = struct.unpack_from('<IIII', d, 2112)
    al = lambda x: (x + page - 1) // page * page
    rd_off = al(hdr); table_off = rd_off + al(rsz) + al(dtbsz)

    frags = []
    for i in range(tnum):
        sz, off, typ = struct.unpack_from('<III', d, table_off + i * tesz)
        frags.append(d[rd_off + off:rd_off + off + sz])

    done = False; new_frags = []
    for fi, raw in enumerate(frags):
        if done: new_frags.append(raw); continue
        blocks = split_legacy(raw)
        dec = [lz4_decode_block(b) for b in blocks]
        data = b''.join(dec)
        hit = cpio_find(data, 'xhci-exynos.ko')
        if not hit: new_frags.append(raw); continue
        ko_off, ko_len = hit
        ko = data[ko_off:ko_off + ko_len]
        pf = probe_file_offset(ko, 0)
        if pf is None: print('xhci_exynos_probe symbol not found'); return 3
        w = lambda rel: struct.unpack_from('<I', ko, pf + rel)[0]
        if w(PATCH_REL) == NEW_FIRST: print('already patched'); return 0
        if w(PATCH_REL) != OLD_FIRST or w(OLD_FAULT_REL) != OLD_FAULT:
            print('xhci-exynos.ko does not match the known buggy build (%#x, %#x); leaving image untouched'
                  % (w(PATCH_REL), w(OLD_FAULT_REL))); return 3
        pos = ko_off + pf + PATCH_REL
        acc = 0; bi = 0
        for bi, blk in enumerate(dec):
            if pos < acc + len(blk): break
            acc += len(blk)
        if pos + 4 > acc + len(dec[bi]): print('patch straddles an LZ4 block; unsupported'); return 1
        nb = bytearray(dec[bi]); struct.pack_into('<I', nb, pos - acc, NEW_FIRST)
        enc = lz4_encode_block(bytes(nb))
        assert lz4_decode_block(enc) == bytes(nb), 'LZ4 re-encode round-trip failed'
        blocks[bi] = enc
        out = bytearray(b'\x02\x21\x4c\x18')
        for b in blocks: out += struct.pack('<I', len(b)) + b
        new_frags.append(bytes(out)); done = True
        print('patched fragment %d, LZ4 block %d: %d -> %d bytes' % (fi, bi, len(raw), len(out)))
    if not done: print('xhci-exynos.ko not found in vendor ramdisk'); return 3

    # rebuild: header + ramdisk fragments + unchanged dtb/table/bootconfig
    blob = bytearray(); entries = []
    for i, fr in enumerate(new_frags):
        entries.append((len(fr), len(blob))); blob += fr
    new_rsz = len(blob)
    head = bytearray(d[:rd_off]); struct.pack_into('<I', head, 24, new_rsz)
    tail = bytearray(d[rd_off + al(rsz):])
    t0 = al(dtbsz)
    for i, (sz, off) in enumerate(entries):
        struct.pack_into('<II', tail, t0 + i * tesz, sz, off)
    img = bytes(head) + bytes(blob) + b'\0' * (al(new_rsz) - new_rsz) + bytes(tail)
    open(dst, 'wb').write(img)
    print('wrote %s (%d bytes, was %d)' % (dst, len(img), len(d)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
