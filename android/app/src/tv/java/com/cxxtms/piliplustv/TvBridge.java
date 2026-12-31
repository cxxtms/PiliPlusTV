package com.cxxtms.piliplustv;

import android.app.UiModeManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.provider.Settings;

import com.github.dart_lang.jni_flutter.JniFlutterPlugin;

/** What the TV version needs from Android. Called from lib/tv/tv_bridge.dart. */
public final class TvBridge {
    private static WifiManager.MulticastLock multicastLock;

    private TvBridge() {
    }

    private static Context getContext() {
        return JniFlutterPlugin.getApplicationContext();
    }

    public static boolean isTv() {
        Context context = getContext();
        UiModeManager uiMode = context.getSystemService(UiModeManager.class);
        if (uiMode != null
                && uiMode.getCurrentModeType() == Configuration.UI_MODE_TYPE_TELEVISION) {
            return true;
        }
        return context.getPackageManager().hasSystemFeature(PackageManager.FEATURE_LEANBACK);
    }

    /** The name the owner gave the TV ("Living room TV"), else its model. */
    public static String deviceName() {
        String name = Settings.Global.getString(
                getContext().getContentResolver(), Settings.Global.DEVICE_NAME);
        return name == null || name.isEmpty() ? Build.MODEL : name;
    }

    /** Wi-Fi drops multicast packets, such as a phone's search, without this lock. */
    public static synchronized void acquireMulticastLock() {
        if (multicastLock == null) {
            WifiManager wifi = getContext().getSystemService(WifiManager.class);
            if (wifi == null) return;
            multicastLock = wifi.createMulticastLock("piliplus-tv-cast");
            multicastLock.setReferenceCounted(false);
        }
        multicastLock.acquire();
    }

    public static synchronized void releaseMulticastLock() {
        if (multicastLock != null && multicastLock.isHeld()) {
            multicastLock.release();
        }
    }

    public static boolean hasHardwareDecoder(String mimeType) {
        for (MediaCodecInfo info
                : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
            if (info.isEncoder() || !isHardware(info)) continue;
            for (String type : info.getSupportedTypes()) {
                if (type.equalsIgnoreCase(mimeType)) return true;
            }
        }
        return false;
    }

    private static boolean isHardware(MediaCodecInfo info) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            return info.isHardwareAccelerated();
        }
        String name = info.getName().toLowerCase(java.util.Locale.ROOT);
        return !name.startsWith("omx.google.") && !name.startsWith("c2.android.");
    }
}
