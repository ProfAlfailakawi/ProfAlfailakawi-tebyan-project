package kw.edu.tebyan.app;

import com.getcapacitor.JSArray;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;

/** The page hands over the public questions it has loaded (src/lib/widgetQuestions.ts). Nothing else crosses. */
@CapacitorPlugin(name = "TebyanWidgets")
public class TebyanWidgetsPlugin extends Plugin {
    @PluginMethod
    public void publish(PluginCall call) {
        JSArray questions = call.getArray("questions");
        if (questions == null || questions.length() == 0) {
            call.reject("questions required");
            return;
        }
        TebyanWidgets.store(getContext(), TebyanBriefing.make(questions, Boolean.TRUE.equals(call.getBoolean("english", false))));
        call.resolve();
    }
}
