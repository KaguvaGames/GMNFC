package ${YYAndroidPackageName};

import android.nfc.cardemulation.HostApduService;
import android.os.Bundle;

// Android's host card emulation for nfc_share_start(): another phone reads the game's own message as a Type 4 tag.
// In the manifest only when the extension option "Share a message with other phones" is on, and only for the NDEF
// application (res/xml/gmnfc_share.xml). Android answers with a random id; this service never sets one.
public class GMNFCShare extends HostApduService {

    private final GMNFCType4 type4 = new GMNFCType4();

    @Override
    public byte[] processCommandApdu(byte[] apdu, Bundle extras) {
        byte[] r = type4.answer(apdu);
        if (GMNFCType4.trace) android.util.Log.i("yoyo", "GMNFC share: " + GMNFCType4.hex(apdu) + " -> " + GMNFCType4.hex(r));
        return r;
    }

    @Override
    public void onDeactivated(int reason) {
        if (GMNFCType4.trace) android.util.Log.i("yoyo", "GMNFC share: reader gone (" + reason + ")");
        type4.reset();
    }
}
