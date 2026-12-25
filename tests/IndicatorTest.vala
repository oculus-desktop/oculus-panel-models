/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The indicator and its popover against a fake model service on a private session bus */

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

[DBus (name = "com.oculusdesktop.Models1")]
public class FakeModels : Object {
    public signal void loaded_changed (string id, string device);

    [DBus (visible = false)]
    public string loaded_id = "gemma";
    [DBus (visible = false)]
    public string loaded_device = "gpu";

    public string[] get_loaded () throws Error {
        return { loaded_id, loaded_device };
    }

    public string get_catalog () throws Error {
        return """{"models": [{"id": "gemma", "name": "Gemma 4"}, {"id": "qwen", "name": "Qwen 3.6"}]}""";
    }
}

private delegate bool Condition ();

private DBusConnection bus;
private FakeModels fake;

private void wait_for (Condition condition) {
    var deadline = get_monotonic_time () + 5 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

private void bus_call (string method, Variant args) {
    try {
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", method, args, null,
            DBusCallFlags.NONE, -1);
    } catch (Error e) {
        error (e.message);
    }
}

private T[] find_all<T> (Gtk.Widget widget) {
    T[] found = {};
    if (widget.get_type ().is_a (typeof (T))) {
        found += (T) widget;
    }

    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        foreach (var match in find_all<T> (child)) {
            found += match;
        }
    }

    return found;
}

private void test_device_text () {
    assert_cmpstr (Models.PopoverWidget.device_text ("gpu"), CompareOperator.EQ, "Running on the graphics card");
    assert_true (Models.PopoverWidget.device_text ("gpu-offload").has_suffix ("some of it in system memory"));
    assert_cmpstr (Models.PopoverWidget.device_text ("npu"), CompareOperator.EQ, "Running on the AI accelerator");
    assert_cmpstr (Models.PopoverWidget.device_text ("cpu"), CompareOperator.EQ, "Running on the processor");
    assert_cmpstr (Models.PopoverWidget.device_text ("abacus"), CompareOperator.EQ, "");
}

private void test_follows_the_service () {
    var indicator = new Models.Indicator ();
    var icon = (Gtk.Image) indicator.get_display_widget ();
    var popover = indicator.get_widget ();
    /* No service on the bus: nothing to show */
    assert_false (indicator.visible);
    assert_true (icon.tooltip_text == null || icon.tooltip_text == "");

    bus_call ("RequestName", new Variant ("(su)", "com.oculusdesktop.Models1", 0));
    wait_for (() => indicator.visible);
    var labels = find_all<Gtk.Label> (popover);
    assert_cmpstr (labels[0].label, CompareOperator.EQ, "Gemma 4");
    assert_cmpstr (labels[1].label, CompareOperator.EQ, "Running on the graphics card");
    assert_cmpstr (icon.tooltip_text, CompareOperator.EQ, "Gemma 4: Running on the graphics card");

    /* A model the catalog does not know goes by its id */
    fake.loaded_changed ("homemade", "cpu");
    wait_for (() => labels[0].label == "homemade");
    assert_cmpstr (labels[1].label, CompareOperator.EQ, "Running on the processor");

    fake.loaded_changed ("qwen", "npu");
    wait_for (() => labels[0].label == "Qwen 3.6");

    var settings = new Settings ("com.oculusdesktop.ai");
    settings.set_boolean ("enabled", false);
    wait_for (() => !indicator.visible);
    settings.set_boolean ("enabled", true);
    wait_for (() => indicator.visible);

    fake.loaded_changed ("", "");
    wait_for (() => !indicator.visible);
    assert_true (icon.tooltip_text == null || icon.tooltip_text == "");

    fake.loaded_changed ("gemma", "gpu");
    wait_for (() => indicator.visible);
    bus_call ("ReleaseName", new Variant ("(s)", "com.oculusdesktop.Models1"));
    wait_for (() => !indicator.visible);
    assert_cmpstr (labels[0].label, CompareOperator.EQ, "");
    assert_cmpstr (labels[1].label, CompareOperator.EQ, "");
}

int main (string[] args) {
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (!Gtk.init_check ()) {
        return 77;
    }

    try {
        bus = Bus.get_sync (BusType.SESSION);
    } catch (Error e) {
        error (e.message);
    }
    bus.exit_on_close = false;

    /* The indicator asks the service with blocking calls, so the fake answers from a thread of its own */
    fake = new FakeModels ();
    var context = new MainContext ();
    var loop = new MainLoop (context);
    var ready = 0;
    var service = new Thread<void> ("models", () => {
        context.push_thread_default ();
        try {
            bus.register_object ("/com/oculusdesktop/Models1", fake);
        } catch (Error e) {
            error (e.message);
        }
        AtomicInt.set (ref ready, 1);
        loop.run ();
    });
    while (AtomicInt.get (ref ready) == 0) {
        Thread.usleep (1000);
    }

    Test.add_func ("/models/device-text", test_device_text);
    Test.add_func ("/models/indicator", test_follows_the_service);
    var status = Test.run ();

    loop.quit ();
    service.join ();
    return status;
}
