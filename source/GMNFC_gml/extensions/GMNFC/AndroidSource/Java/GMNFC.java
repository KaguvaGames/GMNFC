package ${YYAndroidPackageName};

import ${YYAndroidPackageName}.GMExtWire.GMFunction;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.pm.PackageManager;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.net.Uri;
import android.nfc.FormatException;
import android.nfc.NdefMessage;
import android.nfc.NdefRecord;
import android.nfc.NfcAdapter;
import android.nfc.NfcManager;
import android.nfc.Tag;
import android.nfc.TagLostException;
import android.nfc.cardemulation.CardEmulation;
import android.nfc.tech.IsoDep;
import android.nfc.tech.MifareClassic;
import android.nfc.tech.MifareUltralight;
import android.nfc.tech.Ndef;
import android.nfc.tech.NdefFormatable;
import android.nfc.tech.NfcA;
import android.nfc.tech.NfcB;
import android.nfc.tech.NfcF;
import android.nfc.tech.NfcV;
import android.nfc.tech.TagTechnology;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Parcelable;
import android.provider.Settings;
import android.util.Base64;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.Arrays;
import java.util.List;

// GMNFC on Android: NfcAdapter's reader mode. The contract is in source/spec.gmidl. Everything that talks to a tag runs on
// one thread of its own, in order; the events go to the game through one callback.
public class GMNFC extends GMNFCInternal {

    private static final String TAG = "GMNFC";
    // NFCError of the script GMNFC_functions
    private static final int OK = 0, UNSUPPORTED = -1, TAG_LOST = -8, NOT_FORMATTED = -9, TOO_BIG = -10, READ_ONLY = -11, PROTECTED = -12,
        DAMAGED = -13, INVALID_ARGUMENT = -14, IO_ERROR = -20;
    private static final int READER_FLAGS = NfcAdapter.FLAG_READER_NFC_A | NfcAdapter.FLAG_READER_NFC_B | NfcAdapter.FLAG_READER_NFC_F
        | NfcAdapter.FLAG_READER_NFC_V;
    private static final String GONE = "the tag was taken away", REFUSED_PAGE = "the tag refused: these pages are locked or ask for a password";

    private volatile GMFunction listener;
    private volatile boolean scanning;
    private volatile Handler work;
    private boolean sound = true;
    private volatile int presenceMs = 250;
    private HandlerThread thread;
    private BroadcastReceiver stateReceiver;
    private Activity stateActivity;
    private Intent launchSeen;
    private String launchEvent = "";

    // The thread's own: the tag that is there
    private Tag tag;
    private int tagNumber;
    private TagTechnology held; // stays connected, to notice when the tag goes away

    // ----------------------------------------------------------------------------------------------------------- helpers

    private static NfcAdapter adapter() {
        Activity activity = RunnerActivity.CurrentActivity;
        if (activity == null) return null;
        NfcManager manager = (NfcManager) activity.getSystemService(Context.NFC_SERVICE);
        return manager == null ? null : manager.getDefaultAdapter();
    }

    private static boolean isOn(NfcAdapter a) {
        try { return a != null && a.isEnabled(); } catch (RuntimeException e) { return false; } // the NFC service died
    }

    private static JSONObject put(JSONObject o, String key, Object value) {
        try { o.put(key, value); } catch (JSONException e) { Log.w(TAG, e.toString()); }
        return o;
    }
    private static JSONObject event(String what) { return put(new JSONObject(), "what", what); }

    private void emit(JSONObject o) {
        GMFunction f = listener;
        if (f != null) f.call(o.toString());
    }

    private static String hex(byte[] b) {
        StringBuilder s = new StringBuilder();
        if (b != null) for (byte v : b) s.append(Character.forDigit((v >> 4) & 15, 16)).append(Character.forDigit(v & 15, 16));
        return s.toString();
    }

    private static String base64(byte[] b) { return b == null ? "" : Base64.encodeToString(b, Base64.NO_WRAP); }

    // An error of a request, with its number
    private static final class Problem extends Exception {
        final int code;
        Problem(int code, String message) { super(message); this.code = code; }
    }

    // ---------------------------------------------------------------------------------------------------------- the game

    @Override
    public String __nfc_sdk_info() {
        NfcAdapter a = adapter();
        boolean on = isOn(a);
        JSONObject o = new JSONObject();
        put(o, "supported", true);
        put(o, "has_reader", a != null);
        put(o, "enabled", on);
        put(o, "backend", "Android NFC");
        put(o, "shows_sheet", false);
        put(o, "needs_press", false);
        put(o, "tells_lost", true);
        put(o, "can_use_pages", true);
        put(o, "can_make_read_only", true);
        put(o, "can_verify", true);
        put(o, "readers", new JSONArray());
        put(o, "can_share", canShare(a));
        put(o, "message", a == null ? "this phone has no NFC" : on ? "" : "NFC is switched off in the settings");
        return o.toString();
    }

    @Override
    public void __nfc_sdk_listen(GMFunction on_event) { listener = on_event; }

    @Override
    public void __nfc_sdk_start(String message, boolean sound, int presence_ms) {
        this.sound = sound;
        presenceMs = Math.max(50, Math.min(presence_ms, 5000));
        if (thread == null) {
            thread = new HandlerThread("GMNFC");
            thread.start();
            work = new Handler(thread.getLooper());
        }
        scanning = true;
        listenToSwitch();
        readerMode(true);
    }

    // The player can switch NFC off and on while the game scans
    private void listenToSwitch() {
        Activity activity = RunnerActivity.CurrentActivity;
        if (activity == null || stateReceiver != null) return;
        stateReceiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                int state = intent.getIntExtra(NfcAdapter.EXTRA_ADAPTER_STATE, 0);
                if (!scanning || (state != NfcAdapter.STATE_ON && state != NfcAdapter.STATE_OFF)) return;
                boolean on = state == NfcAdapter.STATE_ON;
                emit(put(put(event("state"), "enabled", on), "message", on ? "NFC is on" : "NFC is off"));
                if (on) readerMode(true);
            }
        };
        stateActivity = activity;
        IntentFilter filter = new IntentFilter(NfcAdapter.ACTION_ADAPTER_STATE_CHANGED);
        if (Build.VERSION.SDK_INT >= 33) activity.registerReceiver(stateReceiver, filter, Context.RECEIVER_EXPORTED);
        else activity.registerReceiver(stateReceiver, filter);
    }

    @Override
    public void __nfc_sdk_stop(String message, boolean failed) {
        scanning = false;
        readerMode(false);
        if (stateReceiver != null) {
            try { stateActivity.unregisterReceiver(stateReceiver); } catch (IllegalArgumentException e) { /* its activity is gone */ }
            stateReceiver = null;
            stateActivity = null;
        }
        Handler w = work;
        if (w != null) {
            w.removeCallbacksAndMessages(null);
            w.post(() -> forget(false));
        }
    }

    @Override public void __nfc_sdk_message(String message) { }

    @Override
    public boolean __nfc_sdk_open_settings() {
        final Activity activity = RunnerActivity.CurrentActivity;
        if (activity == null || adapter() == null) return false;
        activity.runOnUiThread(() -> {
            try { activity.startActivity(new Intent(Settings.ACTION_NFC_SETTINGS)); }
            catch (RuntimeException e) { Log.w(TAG, "the settings could not be opened: " + e); }
        });
        return true;
    }

    @Override
    public void __nfc_sdk_shutdown() {
        __nfc_sdk_stop("", false);
        listener = null;
        work = null;
        if (thread != null) thread.quitSafely();
        thread = null;
    }

    @Override
    public void __nfc_sdk_request(final int number, final String op, final int wanted, final int first, final int count, final String data, final boolean format) {
        if (op.startsWith("share")) { GMNFCType4.trace = wanted == 1; share(op, data); return; }
        Handler w = work;
        if (w == null || !scanning) return;
        w.post(() -> {
            int error = OK;
            String text = "";
            byte[] bytes = null;
            try {
                if (tag == null || wanted != tagNumber) throw new Problem(TAG_LOST, GONE);
                bytes = run(op, first, count, Base64.decode(data, Base64.DEFAULT), format);
            } catch (Problem e) {
                error = e.code;
                text = e.getMessage();
            } catch (TagLostException e) {
                error = TAG_LOST;
            } catch (FormatException e) {
                error = DAMAGED;
                text = "what is on the tag makes no sense";
            } catch (IOException e) { // Android has the same error for "gone" and for "the chip said no"
                boolean pages = op.startsWith("pages");
                error = !isThere() ? TAG_LOST : pages ? PROTECTED : IO_ERROR;
                text = pages ? REFUSED_PAGE : "the tag did not answer: try again";
            } catch (RuntimeException e) { // SecurityException: "Tag is out of date"
                error = TAG_LOST;
            }
            if (error == TAG_LOST) text = GONE;
            boolean lost = error == TAG_LOST && wanted == tagNumber;
            JSONObject o = put(put(event("answer"), "number", number), "error", error);
            if (scanning) emit(put(put(o, "message", text), "data", base64(bytes)));
            if (lost) forget(true);
        });
    }

    // ----------------------------------------------------------------------------------------------------------- scanning

    private void readerMode(final boolean on) {
        final Activity activity = RunnerActivity.CurrentActivity;
        final NfcAdapter a = adapter();
        if (activity == null || a == null) return;
        activity.runOnUiThread(() -> {
            try {
                if (!on) { a.disableReaderMode(activity); return; }
                if (!scanning || !isOn(a)) return;
                Bundle extras = new Bundle();
                extras.putInt(NfcAdapter.EXTRA_READER_PRESENCE_CHECK_DELAY, presenceMs);
                a.enableReaderMode(activity, found -> { Handler w = work; if (w != null) w.post(() -> discovered(found)); },
                    READER_FLAGS | (sound ? 0 : NfcAdapter.FLAG_READER_NO_PLATFORM_SOUNDS), extras);
            } catch (RuntimeException e) { // the activity is closing, or the NFC service died
                Log.w(TAG, "reader mode: " + e);
            }
        });
    }

    // Android ends the reader mode when the game goes to the background
    @Override public void onResume() { if (scanning) readerMode(true); if (GMNFCType4.showing()) preferred(true); }

    @Override public void onPause() { if (GMNFCType4.showing()) preferred(false); }

    // ------------------------------------------------------------------------------------------------ showing a message

    // Host card emulation of the NDEF application only, when the extension option put the service in the manifest
    private static boolean canShare(NfcAdapter a) {
        Activity activity = RunnerActivity.CurrentActivity;
        if (a == null || activity == null) return false;
        PackageManager pm = activity.getPackageManager();
        if (!pm.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)) return false;
        try { pm.getServiceInfo(new ComponentName(activity, GMNFCShare.class), 0); return true; }
        catch (PackageManager.NameNotFoundException e) { return false; }
    }

    private void share(String op, String data) {
        if (op.equals("share_stop")) { GMNFCType4.show(null, null); preferred(false); return; }
        byte[] message = Base64.decode(data, Base64.DEFAULT);
        if (!GMNFCType4.show(message, () -> emit(event("shared")))) {
            emit(put(put(event("share_stopped"), "error", TOO_BIG), "message", "the message is too long to show"));
            return;
        }
        preferred(true);
    }

    // While the game is in front its message wins over other apps that show the same application
    private void preferred(final boolean on) {
        final Activity activity = RunnerActivity.CurrentActivity;
        final NfcAdapter a = adapter();
        if (activity == null || a == null) return;
        activity.runOnUiThread(() -> {
            try {
                CardEmulation c = CardEmulation.getInstance(a);
                if (on) c.setPreferredService(activity, new ComponentName(activity, GMNFCShare.class));
                else c.unsetPreferredService(activity);
            } catch (RuntimeException e) { Log.w(TAG, "preferred service: " + e); }
        });
    }

    // Cards without NDEF of the kinds that are used for payments, identity, doors and travel are refused: nothing is read
    // from them and the game does not hear their id
    private static boolean refused(Tag t) {
        if (Ndef.get(t) != null || MifareUltralight.get(t) != null || NfcV.get(t) != null) return false;
        if (IsoDep.get(t) != null || NfcB.get(t) != null || NfcF.get(t) != null || MifareClassic.get(t) != null) return true;
        NfcA a = NfcA.get(t);
        return a == null || a.getSak() != 0;
    }

    // The names of the chip's kinds (IsoDep, NfcA...), which Android already knows: told also for a refused card,
    // because they say nothing about its owner. Nothing is read from the card for them.
    private static String techs(Tag t) {
        StringBuilder b = new StringBuilder();
        for (String s : t.getTechList()) { if (b.length() > 0) b.append(','); b.append(s.substring(s.lastIndexOf('.') + 1)); }
        return b.toString();
    }

    private static int kind(Tag t, Ndef ndef) {
        if (MifareUltralight.get(t) != null) return 2;
        if (NfcV.get(t) != null) return 5;
        String type = ndef == null ? "" : ndef.getType();
        if (Ndef.NFC_FORUM_TYPE_1.equals(type)) return 1;
        if (Ndef.NFC_FORUM_TYPE_2.equals(type)) return 2;
        if (Ndef.NFC_FORUM_TYPE_3.equals(type)) return 3;
        if (Ndef.NFC_FORUM_TYPE_4.equals(type)) return 4;
        if (Ndef.MIFARE_CLASSIC.equals(type)) return 6;
        return 0;
    }

    private void discovered(Tag t) {
        forget(true);
        if (!scanning) return;
        if (refused(t)) { emit(put(event("refused"), "techs", techs(t))); return; }
        tag = t;
        tagNumber++;
        Ndef ndef = Ndef.get(t);
        boolean pages = MifareUltralight.get(t) != null;
        boolean blank = ndef == null && !pages && NdefFormatable.get(t) != null;
        JSONObject o = event("tag");
        put(o, "tag", tagNumber);
        put(o, "uid", hex(t.getId()));
        put(o, "kind", kind(t, ndef));
        put(o, "ndef", ndef != null ? "ndef" : blank ? "blank" : "none");
        put(o, "capacity", ndef != null ? ndef.getMaxSize() : 0);
        put(o, "writable", ndef != null ? ndef.isWritable() : blank);
        put(o, "can_lock", ndef != null && ndef.isWritable() && ndef.canMakeReadOnly());
        put(o, "pages", pages);
        put(o, "has_data", false);
        put(o, "data", "");
        put(o, "error", OK);
        put(o, "message", "");
        emit(o);
        Handler w = work;
        if (w != null) w.postDelayed(watch, presenceMs);
    }

    private final Runnable watch = new Runnable() {
        @Override
        public void run() {
            Handler w = work;
            if (tag == null || !scanning || w == null) return;
            if (isThere()) w.postDelayed(this, presenceMs);
            else forget(true);
        }
    };

    // Asks the chip. The connection stays open: a new one each time would restart the tag again and again
    private boolean isThere() {
        if (tag == null) return false;
        try {
            if (held != null && held.isConnected()) return true;
            closeHeld();
            TagTechnology t = Ndef.get(tag);
            if (t == null) t = MifareUltralight.get(tag);
            if (t == null) t = NfcA.get(tag);
            if (t == null) t = NfcV.get(tag);
            if (t == null) return false;
            t.connect();
            held = t;
            return t.isConnected();
        } catch (IOException | RuntimeException e) {
            return false;
        }
    }

    private void closeHeld() {
        try { if (held != null) held.close(); } catch (IOException | RuntimeException e) { /* it is gone */ }
        held = null;
    }

    private void forget(boolean tell) {
        if (tag == null) return;
        closeHeld();
        tag = null;
        Handler w = work;
        if (w != null) w.removeCallbacks(watch);
        if (tell && scanning) emit(put(event("lost"), "tag", tagNumber));
    }

    // ----------------------------------------------------------------------------------------------------------- requests

    // Opens one way to talk to the tag; Android allows one at a time
    @SuppressWarnings("unchecked")
    private <T extends TagTechnology> T open(T t) throws IOException, Problem {
        if (t == null) throw new Problem(UNSUPPORTED, "this tag can't do that");
        if (held != null && held.getClass() == t.getClass() && held.isConnected()) return (T) held;
        closeHeld();
        t.connect();
        held = t;
        return t;
    }

    private byte[] run(String op, int first, int count, byte[] data, boolean format) throws IOException, FormatException, Problem {
        switch (op) {
            case "read": {
                NdefMessage m = open(Ndef.get(tag)).getNdefMessage();
                return m == null ? new byte[0] : m.toByteArray();
            }
            case "write": {
                NdefMessage m;
                try { m = new NdefMessage(data); }
                catch (FormatException e) { throw new Problem(INVALID_ARGUMENT, "Android can't read this message: " + e.getMessage()); }
                if (Ndef.get(tag) == null) {
                    if (!format) throw new Problem(NOT_FORMATTED, "the tag is blank");
                    open(NdefFormatable.get(tag)).format(m);
                    return null;
                }
                Ndef ndef = open(Ndef.get(tag));
                if (!ndef.isWritable()) throw new Problem(READ_ONLY, "the tag is read-only");
                if (data.length > ndef.getMaxSize()) throw new Problem(TOO_BIG, "the message has " + data.length + " bytes, this tag holds " + ndef.getMaxSize());
                ndef.writeNdefMessage(m);
                return null;
            }
            case "lock":
                if (!open(Ndef.get(tag)).makeReadOnly()) throw new Problem(UNSUPPORTED, "Android can't lock this tag");
                return null;
            case "pages_read": {
                if (first < 0 || count < 1 || first + count > 256) throw new Problem(INVALID_ARGUMENT, "no such page");
                MifareUltralight u = open(MifareUltralight.get(tag));
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                for (int p = first; p < first + count; p += 4) { // always 4 pages; after the last page of the chip comes page 0
                    byte[] b = u.readPages(p);
                    int want = Math.min(4, first + count - p) * 4;
                    if (b == null || b.length < want) throw new Problem(PROTECTED, REFUSED_PAGE);
                    out.write(b, 0, want);
                }
                return out.toByteArray();
            }
            case "pages_write": {
                if (first < 2 || data.length == 0 || data.length % 4 != 0 || first + data.length / 4 > 256) throw new Problem(INVALID_ARGUMENT, "no such page");
                MifareUltralight u = open(MifareUltralight.get(tag));
                for (int i = 0; i < data.length / 4; i++) u.writePage(first + i, Arrays.copyOfRange(data, i * 4, i * 4 + 4));
                return null;
            }
        }
        throw new Problem(UNSUPPORTED, "unknown request");
    }

    // ------------------------------------------------------------------------------------------- the game started by a tag

    @Override
    public void onNewIntent(Intent intent) {
        String e = launchOf(intent);
        if (e.isEmpty()) return;
        launchSeen = intent;
        GMFunction f = listener;
        if (f != null) f.call(e);
        else launchEvent = e;
    }

    @Override
    public String __nfc_sdk_launch() {
        String e = launchEvent;
        launchEvent = "";
        if (!e.isEmpty()) return e;
        Activity activity = RunnerActivity.CurrentActivity;
        Intent intent = activity == null ? null : activity.getIntent();
        if (intent == null || intent == launchSeen) return "";
        launchSeen = intent;
        // opened again from the list of recent apps: Android repeats the old intent, but there is no tag now
        if ((intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return "";
        return launchOf(intent);
    }

    @SuppressWarnings("deprecation")
    private static String launchOf(Intent intent) {
        if (intent == null || !NfcAdapter.ACTION_NDEF_DISCOVERED.equals(intent.getAction())) return "";
        try {
            byte[] message = null;
            Parcelable[] all = intent.getParcelableArrayExtra(NfcAdapter.EXTRA_NDEF_MESSAGES);
            if (all != null && all.length > 0 && all[0] instanceof NdefMessage) message = ((NdefMessage) all[0]).toByteArray();
            else if (intent.getData() != null) message = fromLink(intent.getData());
            if (message == null) return "";
            Tag t = intent.getParcelableExtra(NfcAdapter.EXTRA_TAG);
            Ndef ndef = t == null ? null : Ndef.get(t);
            JSONObject o = event("launch");
            put(o, "tag", 0);
            put(o, "uid", hex(intent.getByteArrayExtra(NfcAdapter.EXTRA_ID)));
            put(o, "kind", t == null ? 0 : kind(t, ndef));
            put(o, "ndef", "ndef");
            put(o, "capacity", ndef == null ? 0 : ndef.getMaxSize());
            put(o, "writable", ndef != null && ndef.isWritable());
            put(o, "can_lock", false);
            put(o, "pages", false);
            put(o, "has_data", true);
            put(o, "data", base64(message));
            put(o, "error", OK);
            put(o, "message", "");
            return o.toString();
        } catch (RuntimeException e) { // another app can send anything
            Log.w(TAG, "an intent could not be read: " + e);
            return "";
        }
    }

    // vnd.android.nfc://ext/domain:type without the message itself: only the type is known
    private static byte[] fromLink(Uri uri) {
        List<String> path = uri.getPathSegments();
        if (!"vnd.android.nfc".equals(uri.getScheme()) || path == null || path.isEmpty()) return null;
        int colon = path.get(0).indexOf(':');
        if (colon < 1 || colon == path.get(0).length() - 1) return null;
        return new NdefMessage(NdefRecord.createExternal(path.get(0).substring(0, colon), path.get(0).substring(colon + 1), new byte[0])).toByteArray();
    }
}
