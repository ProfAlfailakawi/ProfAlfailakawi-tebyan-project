package kw.edu.tebyan.app;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** A new day: the widgets are drawn again. */
public final class TebyanWidgetAlarm extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        TebyanWidgets.redraw(context);
    }
}
