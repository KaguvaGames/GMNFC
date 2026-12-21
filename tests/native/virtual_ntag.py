"""A virtual NTAG213 for the real PC/SC service of a Linux machine, through vsmartcard's virtual reader (packages pcscd and
vsmartcard-vpcd). The reader's side of an NTAG is played here: the ATR of PC/SC part 3 and the commands FF CA, FF B0, FF D6.
    python3 virtual_ntag.py [seconds] [passport]        passport: a card that must be refused"""
import socket, struct, sys, time

passport = "passport" in sys.argv
end = time.time() + float(sys.argv[1] if len(sys.argv) > 1 else 60)
atr = [0x3B, 0x8F, 0x80, 1, 0x80, 0x4F, 0x0C, 0xA0, 0, 0, 3, 6, 3, 0, 3, 0, 0, 0, 0]
if passport:
    atr = [0x3B, 0x81, 0x80, 1, 0x80]
check = 0
for b in atr[1:]:
    check ^= b
atr = bytes(atr + [check])
uid = bytes.fromhex("04a1b2c3d4e5f6")
mem = bytearray(180)
mem[0:10] = bytes([uid[0], uid[1], uid[2], 0x88 ^ uid[0] ^ uid[1] ^ uid[2], *uid[3:], uid[3] ^ uid[4] ^ uid[5] ^ uid[6], 0x48])
mem[12:16] = bytes([0xE1, 0x10, 0x12, 0])
mem[16:24] = bytes([1, 3, 0xA0, 0x0C, 0x34, 3, 0, 0xFE])
OK, NO = b"\x90\x00", b"\x63\x00"
silent = False  # a chip that said no is silent until the field starts again
commands = 0


def locked(p):
    if p == 2:
        return False
    if p < 16:
        return bool((mem[10] | mem[11] << 8) >> p & 1)
    return p < 40 and bool((mem[160] | mem[161] << 8) >> ((p - 16) // 2) & 1)


def apdu(c):
    global silent, commands
    commands += 1
    if passport:
        print("THE PASSPORT WAS ASKED SOMETHING", c.hex(), flush=True)
        return b"\x69\x82"
    if silent or len(c) < 5 or c[0] != 0xFF:
        return NO
    if c[1] == 0xCA:
        return uid + OK
    page = c[3]
    if page >= 45 or (c[1] == 0xD6 and (page < 2 or locked(page))):
        silent = True
        return NO
    if c[1] == 0xB0:
        return bytes(mem[(page * 4 + i) % 180] for i in range(c[4])) + OK
    if c[1] == 0xD6 and c[4] == 4 and len(c) == 9:
        for i in range(4):
            if page == 2 and i < 2:
                continue
            mem[page * 4 + i] = (mem[page * 4 + i] | c[5 + i]) if page in (2, 3, 40) else c[5 + i]
        return OK
    return b"\x6D\x00"


s = socket.create_connection(("127.0.0.1", 35963), 10)
s.settimeout(1)


def take(n):
    out = b""
    while len(out) < n:
        try:
            part = s.recv(n - len(out))
        except socket.timeout:
            if time.time() > end:
                raise SystemExit(print(f"end: {commands} commands, locks {mem[8:12].hex()} {mem[12:16].hex()} {mem[160:164].hex()}"))
            continue
        if not part:
            raise SystemExit("the reader closed")
        out += part
    return out


print("card in", flush=True)
while True:
    m = take(struct.unpack(">H", take(2))[0])
    if len(m) == 1:
        if m[0] in (1, 2):
            silent = False
        if m[0] != 4:
            continue
        answer = atr
    else:
        answer = apdu(m)
    s.sendall(struct.pack(">H", len(answer)) + answer)
