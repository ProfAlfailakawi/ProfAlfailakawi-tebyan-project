package kw.edu.tebyan.app;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * What the widgets show, chosen exactly as apple/ios/App/Shared/TebyanBriefing.swift and
 * TebyanBriefingBuild.swift choose it: public question titles with their short answer, nothing of the person.
 * No Android types, so unit tests run it.
 */
final class TebyanBriefing {
    /** Public answers on private family matters not marked «high»: the same ids iOS keeps off the Home Screen. */
    static final Set<String> OFF_WIDGET_IDS = new HashSet<>(Arrays.asList("q-2", "q-3", "q-11", "q-14", "q-15", "q-38", "q-49"));
    private static final int LIMIT = 60;
    /** A longer question is left out rather than cut. */
    private static final int QUESTION_LIMIT = 160;

    static final class Item {
        final String id, question, summary, category;

        Item(String id, String question, String summary, String category) {
            this.id = id;
            this.question = question;
            this.summary = summary; // Never cut.
            this.category = category;
        }
    }

    final List<Item> items;
    final boolean english;

    private TebyanBriefing(List<Item> items, boolean english) {
        this.items = items;
        this.english = english;
    }

    private static String cut(String text, int length) {
        return text.length() > length ? text.substring(0, length) : text;
    }

    /** From the library the page loaded; null when nothing may be shown outside the app. */
    static TebyanBriefing make(JSONArray questions, boolean english) {
        List<JSONObject> pool = new ArrayList<>();
        for (int i = 0; i < questions.length(); i++) {
            JSONObject q = questions.optJSONObject(i);
            if (q == null || "high".equals(q.optString("riskLevel")) || OFF_WIDGET_IDS.contains(q.optString("id"))) continue;
            if (q.optString("quickSummary").isEmpty() || title(q).isEmpty() || title(q).length() > QUESTION_LIMIT || !q.optString("id").matches("[A-Za-z0-9_-]{1,128}")) continue;
            pool.add(q);
        }
        if (pool.isEmpty()) return null;
        Collections.sort(pool, (a, b) -> a.optString("id").compareTo(b.optString("id")));
        // Stable: the daily picks first, each group still in id order.
        Collections.sort(pool, (a, b) -> Boolean.compare(b.optBoolean("isDailyPick"), a.optBoolean("isDailyPick")));
        List<Item> items = new ArrayList<>();
        for (JSONObject q : pool.subList(0, Math.min(LIMIT, pool.size()))) {
            items.add(new Item(q.optString("id"), title(q), q.optString("quickSummary"), cut(q.optString("category"), 60)));
        }
        return new TebyanBriefing(items, english);
    }

    private static String title(JSONObject q) {
        String question = q.optString("question");
        return question.isEmpty() ? q.optString("title") : question;
    }

    String toJson() {
        try {
            JSONArray list = new JSONArray();
            for (Item item : items) {
                list.put(new JSONObject().put("id", item.id).put("question", item.question)
                    .put("summary", item.summary).put("category", item.category));
            }
            return new JSONObject().put("english", english).put("items", list).toString();
        } catch (JSONException error) {
            throw new IllegalStateException(error);
        }
    }

    static TebyanBriefing parse(String text) {
        if (text == null) return null;
        try {
            JSONObject json = new JSONObject(text);
            JSONArray list = json.getJSONArray("items");
            List<Item> items = new ArrayList<>();
            for (int i = 0; i < list.length(); i++) {
                JSONObject q = list.getJSONObject(i);
                items.add(new Item(q.getString("id"), q.getString("question"), q.getString("summary"), q.getString("category")));
            }
            return items.isEmpty() ? null : new TebyanBriefing(items, json.optBoolean("english"));
        } catch (JSONException error) {
            return null;
        }
    }

    private static <T> List<T> turn(List<T> list, long by) {
        if (list.isEmpty()) return list;
        int k = (int) Math.floorMod(by, (long) list.size());
        List<T> out = new ArrayList<>(list.subList(k, list.size()));
        out.addAll(list.subList(0, k));
        return out;
    }

    /** The question for a day: the list turns once a day, in order. */
    Item item(long day) {
        return items.get((int) Math.floorMod(day, (long) items.size()));
    }

    /** Questions beside today's, one per other category first: «نظرة موجزة» takes two, the other widget the third. */
    List<Item> others(long day) {
        Item today = item(day);
        Set<String> used = new HashSet<>();
        used.add(today.id);
        Set<String> categories = new LinkedHashSet<>();
        for (Item item : items) if (!item.category.isEmpty() && !item.category.equals(today.category)) categories.add(item.category);
        List<Item> out = new ArrayList<>();
        for (String category : turn(new ArrayList<>(categories), day)) {
            List<Item> pool = new ArrayList<>();
            for (Item item : items) if (item.category.equals(category)) pool.add(item);
            for (Item item : turn(pool, day)) {
                if (used.add(item.id)) {
                    out.add(item);
                    break;
                }
            }
        }
        for (Item item : turn(items, day)) if (out.size() < 3 && used.add(item.id)) out.add(item);
        if (out.isEmpty()) out.add(today);
        return out;
    }

    Item topic(long day) {
        List<Item> others = others(day);
        return others.get(Math.min(2, others.size() - 1));
    }
}
