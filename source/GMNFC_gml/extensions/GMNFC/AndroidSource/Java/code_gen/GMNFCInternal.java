// ##### extgen :: Auto-generated file do not edit!! #####

package ${YYAndroidPackageName};

import java.nio.ByteBuffer;
import java.util.*;
import ${YYAndroidPackageName}.GMExtWire;
import ${YYAndroidPackageName}.GMExtWire.GMFunction;
import ${YYAndroidPackageName}.GMExtWire.GMValue;

public abstract class GMNFCInternal extends RunnerSocial implements GMNFCInterface {

    private final GMExtWire.DispatchQueue __dispatch_queue = new GMExtWire.DispatchQueue();
    public double __EXT_NATIVE__GMNFC_invocation_handler(ByteBuffer __ret_buffer, double __ret_buffer_length)
    {
        return __dispatch_queue.fetch(__ret_buffer);
    }

    public String __EXT_NATIVE____nfc_sdk_info()
    {
        String __result = __nfc_sdk_info();
        return __result;
    }

    public double __EXT_NATIVE____nfc_sdk_listen(ByteBuffer __arg_buffer, double __arg_buffer_length)
    {
        GMExtWire.order(__arg_buffer);

        // field: on_event, type: Function
        GMFunction on_event = GMExtWire.readGMFunction(__arg_buffer, __dispatch_queue);

        __nfc_sdk_listen(on_event);
        return 0;
    }

    public double __EXT_NATIVE____nfc_sdk_start(String message, double sound, double presence_ms)
    {
        __nfc_sdk_start(message, sound != 0, (int)presence_ms);
        return 0;
    }

    public double __EXT_NATIVE____nfc_sdk_stop(String message, double failed)
    {
        __nfc_sdk_stop(message, failed != 0);
        return 0;
    }

    public double __EXT_NATIVE____nfc_sdk_message(String message)
    {
        __nfc_sdk_message(message);
        return 0;
    }

    public double __EXT_NATIVE____nfc_sdk_request(ByteBuffer __arg_buffer, double __arg_buffer_length)
    {
        GMExtWire.order(__arg_buffer);

        // field: number, type: Int32
        int number = GMExtWire.readI32(__arg_buffer);

        // field: op, type: String
        String op = GMExtWire.readString(__arg_buffer);

        // field: tag, type: Int32
        int tag = GMExtWire.readI32(__arg_buffer);

        // field: first, type: Int32
        int first = GMExtWire.readI32(__arg_buffer);

        // field: count, type: Int32
        int count = GMExtWire.readI32(__arg_buffer);

        // field: data, type: String
        String data = GMExtWire.readString(__arg_buffer);

        // field: format, type: Bool
        boolean format = GMExtWire.readBool(__arg_buffer);

        __nfc_sdk_request(number, op, tag, first, count, data, format);
        return 0;
    }

    public String __EXT_NATIVE____nfc_sdk_launch()
    {
        String __result = __nfc_sdk_launch();
        return __result;
    }

    public double __EXT_NATIVE____nfc_sdk_open_settings()
    {
        boolean __result = __nfc_sdk_open_settings();
        return __result ? 1.0 : 0.0;
    }

    public double __EXT_NATIVE____nfc_sdk_shutdown()
    {
        __nfc_sdk_shutdown();
        return 0;
    }

}