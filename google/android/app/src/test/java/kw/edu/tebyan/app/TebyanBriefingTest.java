package kw.edu.tebyan.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

public class TebyanBriefingTest {
    private static JSONObject q(String id, String category, String risk) throws Exception {
        return new JSONObject().put("id", id).put("question", "question " + id).put("quickSummary", "answer " + id)
            .put("category", category).put("riskLevel", risk);
    }

    @Test public void sensitiveQuestionsStayInsideTheApp() throws Exception {
        JSONArray list = new JSONArray().put(q("q-1", "a", "high")).put(q("q-2", "a", "low")).put(q("q-49", "a", "medium"))
            .put(q("bad id", "a", "low")).put(q("q-9", "a", "low").put("quickSummary", ""));
        assertNull(TebyanBriefing.make(list, false));
        TebyanBriefing b = TebyanBriefing.make(list.put(q("q-7", "a", "low")), false);
        assertEquals(1, b.items.size());
        assertEquals("q-7", b.items.get(0).id);
    }

    @Test public void dailyPicksLeadAndAnswersAreNeverCut() throws Exception {
        StringBuilder answer = new StringBuilder();
        for (int i = 0; i < 500; i++) answer.append('x');
        TebyanBriefing b = TebyanBriefing.make(new JSONArray().put(q("q-1", "a", "low"))
            .put(q("q-4", "b", "low").put("isDailyPick", true).put("quickSummary", answer.toString())), true);
        assertEquals("q-4", b.items.get(0).id);
        TebyanBriefing again = TebyanBriefing.parse(b.toJson());
        assertEquals(500, again.items.get(0).summary.length());
        assertTrue(again.english);
    }

    @Test public void aLongQuestionIsLeftOutNotCut() throws Exception {
        String longest = new String(new char[160]).replace('\0', 'x');
        TebyanBriefing b = TebyanBriefing.make(new JSONArray().put(q("q-20", "a", "low").put("question", longest + "x"))
            .put(q("q-21", "a", "low").put("question", longest)), false);
        assertEquals(1, b.items.size());
        assertEquals(longest, b.items.get(0).question);
    }

    @Test public void noTwoWidgetsShowTheSameQuestion() throws Exception {
        JSONArray list = new JSONArray();
        for (int i = 20; i < 28; i++) list.put(q("q-" + i, "c" + (i % 4), "low"));
        TebyanBriefing b = TebyanBriefing.make(list, false);
        for (long day = 0; day < 10; day++) {
            assertEquals(3, b.others(day).size());
            for (TebyanBriefing.Item other : b.others(day)) assertTrue(!other.id.equals(b.item(day).id));
            assertEquals(b.others(day).get(2).id, b.topic(day).id);
        }
    }
}
