package com.cxxtms.piliplustv;

import androidx.annotation.Nullable;

import io.flutter.plugin.editing.TextInputPlugin;

/** Called from the method that tv.gradle adds to FlutterView. */
public final class TvKeyboard {
    private TvKeyboard() {
    }

    /** For View.onCheckIsTextEditor: whether a text field of Flutter takes what is typed. */
    public static boolean isTextEditor(@Nullable TextInputPlugin plugin) {
        return plugin != null && plugin.getLastInputConnection() != null;
    }
}
