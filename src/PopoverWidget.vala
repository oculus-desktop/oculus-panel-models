/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

public class Models.PopoverWidget : Gtk.Box {
    public signal void close_requested ();

    private Gtk.Label name_label;
    private Gtk.Label device_label;
    private unowned Service service;

    construct {
        service = Service.get_default ();

        name_label = new Gtk.Label ("") {
            halign = START,
            wrap = true,
            xalign = 0,
            max_width_chars = 32,
            margin_start = 12,
            margin_end = 12
        };
        name_label.add_css_class (Granite.STYLE_CLASS_H4_LABEL);

        device_label = new Gtk.Label ("") {
            halign = START,
            wrap = true,
            xalign = 0,
            max_width_chars = 32,
            margin_start = 12,
            margin_end = 12
        };
        device_label.add_css_class (Granite.CssClass.DIM);

        var settings_button = new Wingpanel.PopoverMenuItem () {
            text = _("AI Settings…"),
            margin_bottom = 3
        };
        settings_button.clicked.connect (() => {
            try {
                AppInfo.launch_default_for_uri ("settings://system/ai", null);
            } catch (Error e) {
                warning ("Could not open the AI settings: %s", e.message);
            }
            close_requested ();
        });

        orientation = VERTICAL;
        spacing = 6;
        margin_top = 12;
        margin_bottom = 0;
        width_request = 240;
        append (name_label);
        append (device_label);
        append (new Gtk.Separator (HORIZONTAL) { margin_top = 3 });
        append (settings_button);

        service.notify.connect (update);
        update ();
    }

    public static string device_text (string device) {
        switch (device) {
            case "gpu": return _("Running on the graphics card");
            case "gpu-offload": return _("Running on the graphics card, with some of it in system memory");
            case "npu": return _("Running on the AI accelerator");
            case "cpu": return _("Running on the processor");
            default: return "";
        }
    }

    private void update () {
        name_label.label = service.model_name;
        device_label.label = device_text (service.device);
    }
}
