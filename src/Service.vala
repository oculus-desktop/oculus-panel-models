/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

[DBus (name = "com.oculusdesktop.Models1")]
private interface Models.Remote : Object {
    public abstract string[] get_loaded () throws DBusError, IOError;
    public abstract string get_catalog () throws DBusError, IOError;
    public signal void loaded_changed (string id, string device);
}

/**
 * Follows which model the model service has in memory. It never starts the service: only a service that is already
 * on the bus is watched, so signing in does not load anything.
 */
public class Models.Service : Object {
    public string model_id { get; private set; default = ""; }
    public string model_name { get; private set; default = ""; }
    public string device { get; private set; default = ""; }
    public bool loaded { get { return model_id != ""; } }

    private static Service? instance = null;
    private Remote? remote = null;
    private Json.Object? names = null;

    public static unowned Service get_default () {
        if (instance == null) {
            instance = new Service ();
        }
        return instance;
    }

    private Service () {
        Bus.watch_name (BusType.SESSION, "com.oculusdesktop.Models1", BusNameWatcherFlags.NONE, on_appeared, on_vanished);
    }

    private void on_appeared (DBusConnection connection, string name, string owner) {
        try {
            remote = connection.get_proxy_sync<Remote> (name, "/com/oculusdesktop/Models1", DBusProxyFlags.NONE);
            remote.loaded_changed.connect (apply);
            var now = remote.get_loaded ();
            apply (now[0], now[1]);
        } catch (Error e) {
            warning ("Could not follow the model service: %s", e.message);
        }
    }

    private void on_vanished (DBusConnection connection, string name) {
        remote = null;
        apply ("", "");
    }

    private void apply (string id, string device) {
        model_name = id == "" ? "" : display_name (id);
        this.device = device;
        model_id = id;
    }

    // The catalog's name for the model, or the id when the catalog cannot be read
    private string display_name (string id) {
        try {
            if (names == null) {
                var parser = new Json.Parser ();
                parser.load_from_data (remote.get_catalog ());
                names = parser.get_root ().get_object ();
            }
            foreach (var node in names.get_array_member ("models").get_elements ()) {
                var m = node.get_object ();
                if (m.get_string_member ("id") == id) return m.get_string_member ("name");
            }
        } catch (Error e) {
            debug ("No catalog: %s", e.message);
        }
        return id;
    }
}
