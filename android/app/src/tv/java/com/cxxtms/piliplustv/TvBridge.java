package com.cxxtms.piliplustv;

import android.app.Activity;
import android.app.UiModeManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.View;
import android.view.WindowInsets;
import android.view.inputmethod.InputMethodManager;

import com.github.dart_lang.jni_flutter.JniFlutterPlugin;

/** What the TV version needs from Android. Called from lib/tv/tv_bridge.dart. */
public final class TvBridge {
    private static final long KEYBOARD_CHECK_MS = 100;
    private static final int KEYBOARD_CHECKS = 30;

    private static final Handler mainHandler = new Handler(Looper.getMainLooper());
    private static Runnable keyboardCheck;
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

    /**
     * Gives the keyboard that is about to open the keys of the remote.
     *
     * <p>To save memory, TVs such as the Chromecast refuse an app the connection to the keyboard
     * until it has asked to show it (config_preventImeStartupUnlessTextEditor). Flutter connects
     * first and shows then, so the keyboard comes up, but the app is not connected to it
     * ("Ignoring onBind: cur seq=-1") and keeps the keys for itself. Connecting again once it is
     * there repairs that, provided the view says it is a text editor (see tv.gradle): else the
     * system refuses again and closes the keyboard.
     */
    public static void connectKeyboard(long engineId) {
        // Not later: it throws once the engine is gone.
        Activity activity = JniFlutterPlugin.getActivity(engineId);
        if (activity == null) return;
        mainHandler.post(() -> {
            if (keyboardCheck != null) mainHandler.removeCallbacks(keyboardCheck);
            keyboardCheck = new Runnable() {
                private int checks;

                @Override
                public void run() {
                    View view = activity.getCurrentFocus();
                    if (activity.isDestroyed()) {
                        keyboardCheck = null;
                    } else if (view != null && view.onCheckIsTextEditor()
                            && isKeyboardShown(view)) {
                        keyboardCheck = null;
                        activity.getSystemService(InputMethodManager.class).restartInput(view);
                    } else if (++checks < KEYBOARD_CHECKS) {
                        mainHandler.postDelayed(this, KEYBOARD_CHECK_MS);
                    } else {
                        keyboardCheck = null;
                    }
                }
            };
            mainHandler.postDelayed(keyboardCheck, KEYBOARD_CHECK_MS);
        });
    }

    private static boolean isKeyboardShown(View view) {
        // Before Android 11 there is no way to ask; it has been requested by now.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return true;
        WindowInsets insets = view.getRootWindowInsets();
        return insets != null && insets.isVisible(WindowInsets.Type.ime());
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
