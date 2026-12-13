"""Tek bir COFF nesnesini (yalnızca kernel32 içe aktarmalı) çalıştırılabilir PE32+ dosyasına bağlar."""
import struct, sys
obj = open(sys.argv[1], 'rb').read(); out = sys.argv[2]
mach, nsec, _, symptr, nsym, opt, _ = struct.unpack_from('<HHIIIHH', obj, 0)
strtab = symptr + nsym * 18
def name_of(raw):
    if raw[:4] == b'\0\0\0\0':
        off = struct.unpack('<I', raw[4:8])[0]; s = obj[strtab + off:]; return s[:s.index(b'\0')].decode()
    return raw.rstrip(b'\0').decode()
secs = []
for i in range(nsec):
    h = obj[20 + opt + i * 40: 20 + opt + (i + 1) * 40]
    nm, vs, va, sz, praw, prel, _, nrel, _, ch = struct.unpack('<8sIIIIIIHHI', h)
    secs.append(dict(name=name_of(nm), size=sz, praw=praw, prel=prel, nrel=nrel, ch=ch))
syms = []; i = 0
while i < nsym:
    raw = obj[symptr + i * 18: symptr + i * 18 + 18]
    nm, val, secn, typ, cls, aux = struct.unpack('<8sIhHBB', raw)
    syms.append(dict(name=name_of(nm), val=val, sec=secn, cls=cls)); syms += [None] * aux; i += 1 + aux
BASE, SECT_RVA = 0x140000000, 0x1000
image = bytearray(); sec_rva = {}
for idx, s in enumerate(secs, 1):
    if s['ch'] & 0x02000000 or s['name'].startswith(('.debug', '.drectve', '.llvm')): continue  # atılabilir
    while len(image) % 16: image.append(0)
    sec_rva[idx] = SECT_RVA + len(image)
    if s['ch'] & 0x80: image += b'\0' * s['size']
    else: image += obj[s['praw']: s['praw'] + s['size']]
imports = sorted({s['name'][6:] for s in syms if s and s['sec'] == 0 and s['name'].startswith('__imp_')})
undef = [s['name'] for s in syms if s and s['sec'] == 0 and s['cls'] == 2 and not s['name'].startswith('__imp_')]
if undef: sys.exit('çözülemeyen semboller: %s' % undef)
while len(image) % 16: image.append(0)
n = len(imports)
ilt = SECT_RVA + len(image); iat = ilt + 8 * (n + 1); hn = iat + 8 * (n + 1)
names = bytearray(); hn_rva = []
for f in imports:
    hn_rva.append(hn + len(names)); names += b'\0\0' + f.encode() + b'\0'
    if len(names) % 2: names.append(0)
dll = hn + len(names); names += b'KERNEL32.dll\0'
while (dll + len(names) - (dll - hn)) % 4: names.append(0)
desc = hn + len(names)
thunks = b''.join(struct.pack('<Q', r) for r in hn_rva) + b'\0' * 8
image += thunks + thunks + names + struct.pack('<IIIII', ilt, 0, 0, dll, iat) + b'\0' * 20
iat_of = {f: iat + 8 * k for k, f in enumerate(imports)}
def sym_rva(s):
    if s['sec'] > 0: return sec_rva[s['sec']] + s['val']
    if s['name'].startswith('__imp_'): return iat_of[s['name'][6:]]
    sys.exit('sembol yok: ' + s['name'])
for idx, s in enumerate(secs, 1):
    if idx not in sec_rva: continue
    for r in range(s['nrel']):
        va, si, typ = struct.unpack_from('<IIH', obj, s['prel'] + r * 10)
        P = sec_rva[idx] + va; off = P - SECT_RVA; S = sym_rva(syms[si])
        if 4 <= typ <= 9:
            a = struct.unpack_from('<i', image, off)[0]; struct.pack_into('<i', image, off, S - (P + 4 + (typ - 4)) + a)
        elif typ == 3:
            a = struct.unpack_from('<I', image, off)[0]; struct.pack_into('<I', image, off, S + a)
        elif typ == 1:
            a = struct.unpack_from('<Q', image, off)[0]; struct.pack_into('<Q', image, off, BASE + S + a)
        else: sys.exit('desteklenmeyen yer değiştirme türü %d' % typ)
entry = next(s for s in syms if s and s['name'] == 'entry')
raw_size = (len(image) + 0x1FF) & ~0x1FF; vsize = len(image); image += b'\0' * (raw_size - len(image))
img_size = SECT_RVA + ((vsize + 0xFFF) & ~0xFFF)
dos = bytearray(64); dos[0:2] = b'MZ'; struct.pack_into('<I', dos, 60, 64)
coff = struct.pack('<4sHHIIIHH', b'PE\0\0', 0x8664, 1, 0, 0, 0, 240, 0x0023)
dirs = [(0, 0)] * 16; dirs[1] = (desc, 40); dirs[12] = (iat, 8 * (n + 1))
optional = struct.pack('<HBBIIIIIQIIHHHHHHIIIIHHQQQQII', 0x20B, 14, 0, raw_size, 0, 0, sym_rva(entry), SECT_RVA,
    BASE, 0x1000, 0x200, 6, 0, 0, 0, 6, 0, 0, img_size, 0x200, 0, 2, 0x8100, 0x100000, 0x1000, 0x100000, 0x1000, 0, 16)
optional += b''.join(struct.pack('<II', *d) for d in dirs)
sect = struct.pack('<8sIIIIIIHHI', b'.text', vsize, SECT_RVA, raw_size, 0x200, 0, 0, 0, 0, 0xE0000060)
hdr = bytes(dos) + coff + optional + sect; hdr += b'\0' * (0x200 - len(hdr))
open(out, 'wb').write(hdr + image); print('yazıldı', out, len(hdr) + len(image), 'bayt, içe aktarılan:', ', '.join(imports))
