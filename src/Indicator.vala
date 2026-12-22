/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/**
 * Panel indicator for local AI models. Shown while the model service has a model loaded in memory, so that it is
 * clear when the computer is spending memory and power on one.
 */
public class Models.Indicator : Wingpanel.Indicator {
    private Gtk.Image? icon = null;
    private PopoverWidget? popover_widget = null;
    private unowned Service service;

    public Indicator () {
        GLib.Intl.bindtextdomain (GETTEXT_PACKAGE, LOCALEDIR);
        GLib.Intl.bind_textdomain_codeset (GETTEXT_PACKAGE, "UTF-8");

        Object (code_name: "models");
    }

    construct {
        service = Service.get_default ();
        service.notify.connect (update);
        visible = service.loaded;
    }

    public override Gtk.Widget get_display_widget () {
        if (icon == null) {
            icon = new Gtk.Image.from_icon_name ("oculus-models-symbolic") {
                pixel_size = 24
            };
            update ();
        }
        return icon;
    }

    public override Gtk.Widget? get_widget () {
        if (popover_widget == null) {
            popover_widget = new PopoverWidget ();
            popover_widget.close_requested.connect (() => close ());
        }
        return popover_widget;
    }

    public override void opened () {}

    public override void closed () {}

    private void update () {
        visible = service.loaded;
        if (icon != null) {
            icon.tooltip_text = service.loaded
                ? _("%s: %s").printf (service.model_name, PopoverWidget.device_text (service.device))
                : "";
        }
    }
}

public Wingpanel.Indicator? get_indicator (Module module, Wingpanel.ServerType server_type) {
    debug ("Activating AI Models Indicator");

    if (server_type != Wingpanel.ServerType.SESSION) {
        debug ("Wingpanel is not in session, not loading the AI models indicator");
        return null;
    }

    return new Models.Indicator ();
}
