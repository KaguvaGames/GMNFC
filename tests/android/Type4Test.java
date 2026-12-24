// Tests GMNFCType4 (the message shown to another phone) with the commands a phone sends to read a Type 4 tag.
//   bash tests/android/type4_test.sh   (needs a JDK; it copies the class without its package line)
import java.util.Arrays;

public class Type4Test {
    static int passed, failed;
    static void check(String name, boolean ok) { if (ok) passed++; else { failed++; System.out.println("FAIL " + name); } }
    static byte[] h(String hex) { hex = hex.replace(" ", ""); byte[] b = new byte[hex.length() / 2]; for (int i = 0; i < b.length; i++) b[i] = (byte) Integer.parseInt(hex.substring(i * 2, i * 2 + 2), 16); return b; }
    static String x(byte[] b) { StringBuilder s = new StringBuilder(); for (byte v : b) s.append(String.format("%02x", v)); return s.toString(); }
    static boolean sw(byte[] r, String s) { return x(Arrays.copyOfRange(r, r.length - 2, r.length)).equals(s); }

    public static void main(String[] a) {
        GMNFCType4 t = new GMNFCType4();
        int[] told = { 0 };
        check("nothing shown: the application is not there", sw(t.answer(h("00A4040007D276000085010100")), "6a82"));
        byte[] msg = h("d1010855016e66632e636f6d"); // a web link record
        check("show", GMNFCType4.show(msg, () -> told[0]++));
        check("too long is refused", !GMNFCType4.show(new byte[1025], null) && GMNFCType4.showing());
        check("a payment application is not there", sw(t.answer(h("00A404000E325041592E5359532E444446303100")), "6a82"));
        check("read before select", sw(t.answer(h("00B0000002")), "6982"));
        check("select the NDEF application", sw(t.answer(h("00A4040007D276000085010100")), "9000"));
        check("an unknown file", sw(t.answer(h("00A4000C02E105")), "6a82"));
        check("select the capability container", sw(t.answer(h("00A4000C02E103")), "9000"));
        byte[] cc = t.answer(h("00B000000F"));
        check("CC: MLe at least 15 and MLc at least 1, as the spec asks (iOS refuses a CC with MLc 0)", Integer.parseInt(x(cc).substring(6, 10), 16) >= 0x0F && Integer.parseInt(x(cc).substring(10, 14), 16) >= 1);
        check("CC: version 2.0, file E104, read free, never written", cc.length == 17 && x(cc).startsWith("000f20") && x(cc).substring(14, 30).equals("0406e104000e00ff") && sw(cc, "9000"));
        check("select the NDEF file", sw(t.answer(h("00A4000C02E104")), "9000"));
        byte[] nlen = t.answer(h("00B0000002"));
        check("the length", x(nlen).equals("000c9000"));
        check("not told before the whole message", told[0] == 0);
        byte[] part1 = t.answer(h("00B0000205"));
        byte[] part2 = t.answer(h("00B00007FF"));
        check("read in two parts", x(part1).equals("d1010855019000") && x(part2).equals("6e66632e636f6d9000"));
        check("told once the whole message was read", told[0] == 1);
        t.answer(h("00B0000210"));
        check("told only once per reader", told[0] == 1);
        check("past the end", sw(t.answer(h("00B0001001")), "6b00"));
        check("writing is refused", sw(t.answer(h("00D6000002000000")), "6982"));
        check("an unknown command", sw(t.answer(h("00CA000000")), "6d00"));
        check("another class", sw(t.answer(h("80A4040007D276000085010100")), "6e00"));
        check("too short", sw(t.answer(h("00A4")), "6700"));
        check("a broken select", sw(t.answer(h("00A40400FFD276")), "6700"));
        t.reset();
        check("after the reader left: select again first", sw(t.answer(h("00B0000002")), "6982"));
        t.answer(h("00A4040007D276000085010100")); t.answer(h("00A4000C02E104"));
        t.answer(h("00B00000FF"));
        check("a new reader is told again", told[0] == 2);
        check("stop", GMNFCType4.show(null, null) && !GMNFCType4.showing());
        check("stopped: nothing answers", sw(t.answer(h("00A4040007D276000085010100")), "6a82"));
        java.util.Random r = new java.util.Random(7);
        GMNFCType4.show(msg, null);
        boolean fine = true;
        for (int i = 0; i < 20000 && fine; i++) { byte[] b = new byte[r.nextInt(40)]; r.nextBytes(b); if (r.nextBoolean() && b.length > 1) b[0] = 0; try { byte[] o = t.answer(b); fine = o != null && o.length >= 2; } catch (RuntimeException e) { fine = false; System.out.println(x(b) + " " + e); } }
        check("20000 random commands: always an answer, never a crash", fine);
        System.out.println("checks: " + passed + " passed, " + failed + " failed");
        System.exit(failed == 0 ? 0 : 1);
    }
}
