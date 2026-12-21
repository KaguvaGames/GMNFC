import android.content.Intent;
import android.net.Uri;
import android.nfc.NdefMessage;
import android.nfc.NdefRecord;
import android.os.Parcelable;
import java.lang.reflect.Method;

/** Sends the intent that Android sends when a tag starts a game (NDEF_DISCOVERED with the message), for emulators without NFC.
 *    adb push send_tag.dex /data/local/tmp/ && adb shell CLASSPATH=/data/local/tmp/send_tag.dex app_process / SendTag domain:type '{"nick":"Momo"}'
 *  Android's own "am start" can't add a message. */
public class SendTag {
    public static void main(String[] a) throws Exception {
        String[] name = a[0].split(":");
        NdefRecord r = NdefRecord.createExternal(name[0], name[1], a[1].getBytes("UTF-8"));
        Intent i = new Intent("android.nfc.action.NDEF_DISCOVERED");
        i.setData(Uri.parse("vnd.android.nfc://ext/" + a[0]));
        i.addCategory(Intent.CATEGORY_DEFAULT);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        i.putExtra("android.nfc.extra.NDEF_MESSAGES", new Parcelable[] {new NdefMessage(r)});
        i.putExtra("android.nfc.extra.ID", new byte[] {4, 1, 2, 3, 4, 5, 6});
        Object service = Class.forName("android.app.ActivityManager").getMethod("getService").invoke(null);
        for (Method m : service.getClass().getMethods()) {
            if (!m.getName().equals("startActivityAsUserWithFeature")) continue;
            Class<?>[] t = m.getParameterTypes();
            Object[] v = new Object[t.length];
            boolean first = true;
            for (int k = 0; k < t.length; k++) {
                if (t[k] == int.class) v[k] = 0;
                else if (t[k] == Intent.class) v[k] = i;
                else if (t[k] == String.class && first) { v[k] = "com.android.shell"; first = false; }
            }
            System.out.println("start: " + m.invoke(service, v));
            return;
        }
        System.out.println("no way to start found");
    }
}
