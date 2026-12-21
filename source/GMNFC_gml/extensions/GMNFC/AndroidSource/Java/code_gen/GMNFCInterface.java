// ##### extgen :: Auto-generated file do not edit!! #####

package ${YYAndroidPackageName};
import ${YYAndroidPackageName}.GMExtWire.GMFunction;
import ${YYAndroidPackageName}.GMExtWire.GMValue;

public interface GMNFCInterface {
    public String __nfc_sdk_info();
    public void __nfc_sdk_listen(GMFunction on_event);
    public void __nfc_sdk_start(String message, boolean sound, int presence_ms);
    public void __nfc_sdk_stop(String message, boolean failed);
    public void __nfc_sdk_message(String message);
    public void __nfc_sdk_request(int number, String op, int tag, int first, int count, String data, boolean format);
    public String __nfc_sdk_launch();
    public boolean __nfc_sdk_open_settings();
    public void __nfc_sdk_shutdown();
}