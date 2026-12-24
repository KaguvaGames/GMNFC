package ${YYAndroidPackageName};

// The game's own NDEF message, shown to another phone as an NFC Forum Type 4 tag: only the NDEF application
// (D2760000850101), its capability container (file E103) and its NDEF file (E104). Read-only: every write is refused.
// It shows only the message the game gave; it never copies another tag or its id (Android picks a random id itself).
// Plain Java with no Android classes, so tests/android/Type4Test.java runs it on any computer.
final class GMNFCType4 {

    static final byte[] NDEF_APP = { (byte) 0xD2, 0x76, 0x00, 0x00, (byte) 0x85, 0x01, 0x01 };
    static final int MAX_MESSAGE = 1024;
    static final byte[] OK = { (byte) 0x90, 0x00 }, NOT_FOUND = { 0x6A, (byte) 0x82 }, WRONG_P1P2 = { 0x6B, 0x00 },
        NOT_ALLOWED = { 0x69, (byte) 0x82 }, UNKNOWN_INS = { 0x6D, 0x00 }, WRONG_LENGTH = { 0x67, 0x00 }, NO_CLASS = { 0x6E, 0x00 };

    interface Reads { void wholeMessageRead(); }

    private static volatile byte[] file;    // NLEN (2 bytes) + the message, or null: nothing is shown
    private static volatile Reads reads;
    private boolean app;                      // the NDEF application is selected
    private byte[] selected;                  // the selected file
    private boolean told;                     // wholeMessageRead was called for this reader

    /** The message to show, or null to show nothing. Too long: false */
    static boolean show(byte[] message, Reads r) {
        if (message != null && message.length > MAX_MESSAGE) return false;
        reads = r;
        if (message == null) { file = null; return true; }
        byte[] f = new byte[message.length + 2];
        f[0] = (byte) (message.length >> 8);
        f[1] = (byte) message.length;
        System.arraycopy(message, 0, f, 2, message.length);
        file = f;
        return true;
    }

    static boolean showing() { return file != null; }

    /** Logs every command and answer in hex (test builds only: they hold only the game's own message, never an id) */
    static volatile boolean trace;

    static String hex(byte[] b) {
        if (b == null) return "null";
        StringBuilder s = new StringBuilder(b.length * 2);
        for (byte x : b) s.append(String.format("%02X", x & 0xFF));
        return s.toString();
    }

    private static byte[] capabilityContainer(int fileSize) {
        int max = Math.max(fileSize, 5);        // the spec's smallest NDEF file is 5 bytes
        return new byte[] {
            0x00, 0x0F,                         // CCLEN
            0x20,                               // mapping version 2.0
            0x00, (byte) 0xFF,                  // MLe: up to 255 bytes in one READ BINARY
            0x00, (byte) 0xFF,                  // MLc: must be 1 or more (iOS refuses 0); writes are refused below anyway
            0x04, 0x06,                         // NDEF file control TLV
            (byte) 0xE1, 0x04,                  // its file id
            (byte) (max >> 8), (byte) max,      // its size
            0x00,                               // read: free
            (byte) 0xFF                         // write: never
        };
    }

    /** Called when the reader goes away */
    void reset() { app = false; selected = null; told = false; }

    byte[] answer(byte[] apdu) {
        byte[] f = file;
        if (f == null) return NOT_FOUND;
        if (apdu == null || apdu.length < 4) return WRONG_LENGTH;
        if ((apdu[0] & 0xFF) != 0x00) return NO_CLASS;
        int ins = apdu[1] & 0xFF, p1 = apdu[2] & 0xFF, p2 = apdu[3] & 0xFF;
        switch (ins) {
            case 0xA4: { // SELECT
                if (apdu.length < 5) return WRONG_LENGTH;
                int lc = apdu[4] & 0xFF;
                if (apdu.length < 5 + lc) return WRONG_LENGTH;
                byte[] what = java.util.Arrays.copyOfRange(apdu, 5, 5 + lc);
                if (p1 == 0x04) { // by name: only the NDEF application
                    if (!java.util.Arrays.equals(what, NDEF_APP)) { app = false; selected = null; return NOT_FOUND; }
                    app = true; selected = null; told = false;
                    return OK;
                }
                if (p1 == 0x00 && lc == 2 && app) { // by file id
                    int id = ((what[0] & 0xFF) << 8) | (what[1] & 0xFF);
                    if (id == 0xE103) { selected = capabilityContainer(f.length); return OK; }
                    if (id == 0xE104) { selected = f; return OK; }
                }
                return NOT_FOUND;
            }
            case 0xB0: { // READ BINARY
                if (!app || selected == null) return NOT_ALLOWED;
                int offset = (p1 << 8) | p2;
                if ((p1 & 0x80) != 0 || offset > selected.length) return WRONG_P1P2;
                int le = apdu.length > 4 ? apdu[apdu.length - 1] & 0xFF : 0;
                if (le == 0) le = 256;
                int n = Math.min(le, selected.length - offset);
                byte[] r = new byte[n + 2];
                System.arraycopy(selected, offset, r, 0, n);
                r[n] = (byte) 0x90;
                r[n + 1] = 0x00;
                if (selected == f && offset + n >= f.length && !told) {
                    told = true;
                    Reads t = reads;
                    if (t != null) t.wholeMessageRead();
                }
                return r;
            }
            case 0xD6: case 0xD0: case 0xE2: case 0xDA: case 0xDB: // UPDATE BINARY, WRITE BINARY, APPEND RECORD, PUT DATA: read-only
                return NOT_ALLOWED;
            default:
                return UNKNOWN_INS;
        }
    }
}
