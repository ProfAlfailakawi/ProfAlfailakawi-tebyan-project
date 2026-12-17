package kw.edu.tebyan.app;

import android.annotation.SuppressLint;
import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.os.Build;
import android.os.Bundle;
import android.text.Layout;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.util.Log;
import android.util.TypedValue;
import android.view.View;
import android.widget.RemoteViews;
import java.util.List;
import java.util.TimeZone;

/**
 * The three widgets, a quiet manuscript page: today's question, two questions from other categories, and one more.
 * They only read what the app stored; a tap only opens the app. An answer is shown whole or not at all.
 */
public class TebyanWidgets extends AppWidgetProvider {
    private static final String PREFS = "tebyan.widgets", KEY = "briefing";
    /** The diamond (5dp) and 4dp above and below. */
    private static final int THREAD = 13;
    private static final Class<?>[] PROVIDERS = {TebyanDailyWidget.class, TebyanIndexWidget.class, TebyanTopicWidget.class};

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        redraw(context);
    }

    @Override
    public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) {
        redraw(context);
    }

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    /** Null takes the old list off the Home Screen. The same reading again writes and redraws nothing. */
    static void store(Context context, TebyanBriefing briefing) {
        String next = briefing == null ? null : briefing.toJson();
        String previous = prefs(context).getString(KEY, null);
        if (next == null ? previous == null : next.equals(previous)) return;
        prefs(context).edit().putString(KEY, next).apply();
        redraw(context);
    }

    /** The local calendar day, numbered from 1 January of year 1. */
    static long day(long now) {
        return Math.floorDiv(now + TimeZone.getDefault().getOffset(now), 86400000L) + 719163;
    }

    static void redraw(Context context) {
        try {
            Context app = context.getApplicationContext();
            AppWidgetManager manager = AppWidgetManager.getInstance(app);
            TebyanBriefing briefing = TebyanBriefing.parse(prefs(app).getString(KEY, null));
            long now = System.currentTimeMillis();
            boolean placed = false;
            for (Class<?> provider : PROVIDERS) {
                for (int id : manager.getAppWidgetIds(new ComponentName(app, provider))) {
                    placed = true;
                    Bundle options = manager.getAppWidgetOptions(id);
                    // The smallest size the launcher gives in either orientation: an answer must fit both.
                    manager.updateAppWidget(id, render(app, provider, briefing,
                        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 110),
                        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110), day(now)));
                }
            }
            // The question turns by itself after local midnight: an inexact, non-waking alarm, no permission needed.
            AlarmManager alarms = app.getSystemService(AlarmManager.class);
            if (placed && alarms != null) {
                long midnight = (Math.floorDiv(now + TimeZone.getDefault().getOffset(now), 86400000L) + 1) * 86400000L
                    - TimeZone.getDefault().getOffset(now);
                alarms.set(AlarmManager.RTC, midnight + 1000, PendingIntent.getBroadcast(app, 0,
                    new Intent(app, TebyanWidgetAlarm.class), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
            }
        } catch (Exception error) {
            Log.w("TebyanWidgets", "redraw failed: " + error);
        }
    }

    /** The text as the widget's TextView will lay it out, at this width and the person's own font size. */
    // Layout.BREAK_STRATEGY_SIMPLE equals LineBreaker's constant; LineBreaker itself needs API 29.
    @SuppressLint("WrongConstant")
    private static StaticLayout measure(Context context, String text, float sp, boolean bold, float widthDp) {
        float density = context.getResources().getDisplayMetrics().density;
        TextPaint paint = new TextPaint(TextPaint.ANTI_ALIAS_FLAG);
        paint.setTextSize(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, context.getResources().getDisplayMetrics()));
        paint.setTypeface(bold ? Typeface.DEFAULT_BOLD : Typeface.DEFAULT);
        StaticLayout.Builder builder = StaticLayout.Builder.obtain(text, 0, text.length(), paint, Math.max(1, (int) (widthDp * density)))
            .setAlignment(Layout.Alignment.ALIGN_NORMAL).setIncludePad(false)
            .setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE).setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE);
        // A TextView gives Arabic its own font's line height; measure the same way or the answer's last line is lost.
        if (Build.VERSION.SDK_INT >= 28) builder.setUseLineSpacingFromFallbacks(true);
        return builder.build();
    }

    /** The height in dp of the lines the widget will show. */
    private static float height(Context context, String text, float sp, boolean bold, float widthDp, int maxLines) {
        StaticLayout layout = measure(context, text, sp, bold, widthDp);
        int lines = Math.min(maxLines, layout.getLineCount());
        return lines == 0 ? 0 : layout.getLineBottom(lines - 1) / context.getResources().getDisplayMetrics().density;
    }

    /** An answer is only ever shown under its whole question. */
    private static boolean whole(Context context, String question, float widthDp, int maxLines) {
        return measure(context, question, 14, true, widthDp).getLineCount() <= maxLines;
    }

    static RemoteViews render(Context context, Class<?> provider, TebyanBriefing briefing, int width, int height, long day) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.widget_tebyan);
        views.setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(context, 40,
            new Intent(context, MainActivity.class).setAction(Intent.ACTION_MAIN), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        boolean english = briefing != null && briefing.english;
        views.setInt(android.R.id.background, "setLayoutDirection", english ? View.LAYOUT_DIRECTION_LTR : View.LAYOUT_DIRECTION_RTL);
        boolean wide = width >= 220, tall = height >= 180;
        String qawl = english ? "Qawl Fasl" : "قول فصل";
        // Measured narrower than drawn: a TextView can break a line a little earlier than StaticLayout does,
        // and an extra measured line only hides an answer, never cuts one.
        float inner = width - 32 - 12;
        // What is left under the padding, less a little air; every other line is measured at its real size.
        float room = height - 32 - 8;
        if (briefing == null) {
            views.setTextViewText(R.id.tw_head, qawl);
            views.setTextViewText(R.id.tw_question, english ? "The page is still blank" : "الصفحة لم تُكتب بعد");
            show(views, R.id.tw_summary, english ? "Open Tebyan and visit Qawl Fasl" : "افتح تبيان وادخل «قول فصل»");
            return views;
        }
        if (provider == TebyanIndexWidget.class) {
            List<TebyanBriefing.Item> others = briefing.others(day);
            TebyanBriefing.Item first = others.get(0);
            String ask = english ? "Ask Tebyan" : "اسأل تبيان";
            String head = wide ? (english ? "Also in Qawl Fasl" : "من أبواب قول فصل") : first.category;
            views.setTextViewText(R.id.tw_head, head);
            room -= headHeight(context, head, inner);
            views.setTextViewText(R.id.tw_question, first.question);
            if (tall) {
                views.setViewVisibility(R.id.tw_ask, View.VISIBLE);
                views.setTextViewText(R.id.tw_ask, ask);
                // The capsule: its words and 3dp above and below.
                room -= height(context, ask, 11, true, inner - 24, 1) + 6;
            }
            if (wide && others.size() > 1) {
                TebyanBriefing.Item second = others.get(1);
                show(views, R.id.tw_label, first.category);
                views.setInt(R.id.tw_question, "setMaxLines", tall ? 2 : 1);
                views.setViewVisibility(R.id.tw_thread, View.VISIBLE);
                show(views, R.id.tw_label2, second.category);
                show(views, R.id.tw_question2, second.question);
                views.setInt(R.id.tw_question2, "setMaxLines", tall ? 2 : 1);
                float used = height(context, first.category, 11, true, inner, 1) + height(context, second.category, 11, true, inner, 1)
                    + THREAD + height(context, first.question, 14, true, inner, tall ? 2 : 1)
                    + height(context, second.question, 14, true, inner, tall ? 2 : 1);
                // As many answers as fit whole: both, the first, or none.
                float one = height(context, first.summary, 12, false, inner, Integer.MAX_VALUE);
                if (tall && whole(context, first.question, inner, 2) && used + one <= room) {
                    show(views, R.id.tw_summary, first.summary);
                    if (whole(context, second.question, inner, 2) && used + one + height(context, second.summary, 12, false, inner, Integer.MAX_VALUE) <= room) {
                        show(views, R.id.tw_summary2, second.summary);
                    }
                }
            }
            return views;
        }
        TebyanBriefing.Item item = provider == TebyanDailyWidget.class ? briefing.item(day) : briefing.topic(day);
        String head = provider == TebyanDailyWidget.class
            ? (english ? "Question of the day" : "سؤال اليوم") : item.category.isEmpty() ? qawl : item.category;
        views.setTextViewText(R.id.tw_head, head);
        room -= headHeight(context, head, inner);
        views.setTextViewText(R.id.tw_question, item.question);
        int lines = wide && !tall ? 2 : 4;
        views.setInt(R.id.tw_question, "setMaxLines", lines);
        if (wide && whole(context, item.question, inner, lines) && height(context, item.question, 14, true, inner, lines) + THREAD
                + height(context, item.summary, 12, false, inner, Integer.MAX_VALUE) <= room) {
            views.setViewVisibility(R.id.tw_thread, View.VISIBLE);
            show(views, R.id.tw_summary, item.summary);
        }
        return views;
    }

    /** The head row: the 13dp rosette or its words, whichever is taller. */
    private static float headHeight(Context context, String head, float inner) {
        return Math.max(13, height(context, head, 12, true, inner - 18, 1));
    }

    private static void show(RemoteViews views, int id, String text) {
        views.setViewVisibility(id, View.VISIBLE);
        views.setTextViewText(id, text);
    }
}
