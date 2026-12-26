/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The indicator and its popover against a fake model service on a private session bus of the test's own */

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

private TestDBus test_bus;

private void wait_for (Condition condition) {
    var deadline = get_monotonic_time () + 5 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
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

// Granite asks the desktop portal whether dark style is preferred. A stand-in answers "no preference".
private DBusMessage? answer_portal (DBusConnection connection, owned DBusMessage message, bool incoming) {
    if (!incoming || message.get_message_type () != DBusMessageType.METHOD_CALL
        || message.get_interface () != "org.freedesktop.portal.Settings") {
        return message;
    }

    var no_preference = new Variant.uint32 (0);
    var reply = new DBusMessage.method_reply (message);
    if (message.get_member () == "ReadAll") {
        reply.set_body (new Variant.parsed ("(@a{sa{sv}} {},)"));
    } else if (message.get_body ().get_child_value (1).get_string () != "color-scheme") {
        reply = new DBusMessage.method_error_literal (message, "org.freedesktop.portal.Error.NotFound",
                                                      "no such setting");
    } else if (message.get_member () == "Read") {
        reply.set_body (new Variant.tuple ({ new Variant.variant (new Variant.variant (no_preference)) }));
    } else {
        reply.set_body (new Variant.tuple ({ new Variant.variant (no_preference) }));
    }
    try {
        connection.send_message (reply, DBusSendMessageFlags.NONE, null);
    } catch (Error e) {
        warning ("%s", e.message);
    }
    return null;
}

private DBusConnection portal;

private void start_portal (string address) {
    try {
        portal = new DBusConnection.for_address_sync (address,
            DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
        portal.add_filter (answer_portal);
        portal.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                          new Variant ("(su)", "org.freedesktop.portal.Desktop", 0), null, DBusCallFlags.NONE, -1);
    } catch (Error e) {
        error (e.message);
    }
}

private void test_device_text () {
    assert_cmpstr (Models.PopoverWidget.device_text ("gpu"), CompareOperator.EQ, "Running on the graphics card");
    assert_true (Models.PopoverWidget.device_text ("gpu-offload").has_suffix ("some of it in system memory"));
    assert_cmpstr (Models.PopoverWidget.device_text ("npu"), CompareOperator.EQ, "Running on the AI accelerator");
    assert_cmpstr (Models.PopoverWidget.device_text ("cpu"), CompareOperator.EQ, "Running on the processor");
    assert_cmpstr (Models.PopoverWidget.device_text ("abacus"), CompareOperator.EQ, "");
}

/* The fake service, ready to take its name, and an indicator watching for it */
private class Fixture {
    private DBusConnection bus;
    private FakeModels fake;
    private MainLoop? loop = null;
    private Thread<void> service;
    private Models.Indicator indicator;

    public void set_up () {
        try {
            bus = new DBusConnection.for_address_sync (test_bus.get_bus_address (),
                DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
        } catch (Error e) {
            error (e.message);
        }

        /* The indicator asks the service with blocking calls, so the fake answers from a thread of its own */
        fake = new FakeModels ();
        var context = new MainContext ();
        loop = new MainLoop (context);
        var ready = 0;
        service = new Thread<void> ("models", () => {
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

        indicator = new Models.Indicator ();
    }

    public void tear_down () {
        if (loop == null) {
            return;
        }
        indicator = null;
        new Settings ("com.oculusdesktop.ai").reset ("enabled");
        loop.quit ();
        service.join ();
        loop = null;
        try {
            bus.close_sync ();
        } catch (Error e) {
            error (e.message);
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

    public void follows_the_service () {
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
}

int main (string[] args) {
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }

    /* A session bus of the test's own. Starting one forgets the display. */
    var display = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    var runtime = Environment.get_variable ("XDG_RUNTIME_DIR");
    test_bus = new TestDBus (TestDBusFlags.NONE);
    test_bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }
    if (wayland != null) {
        Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
    }
    if (runtime != null) {
        Environment.set_variable ("XDG_RUNTIME_DIR", runtime, true);
    }
    /* The system bus is the test's own too, so the real one is never used */
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", test_bus.get_bus_address (), true);
    start_portal (test_bus.get_bus_address ());
    if (!Gtk.init_check ()) {
        test_bus.stop ();
        return 77;
    }

    var fixture = new Fixture ();
    Test.add_func ("/models/device-text", test_device_text);
    var suite = new TestSuite ("indicator");
    suite.add (new TestCase ("follows-the-service", fixture.set_up,
                             (TestFixtureFunc) fixture.follows_the_service, fixture.tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    var status = Test.run ();

    test_bus.stop ();
    return status;
}
