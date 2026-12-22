# Wingpanel AI Models Indicator

Shows in the Oculus Desktop panel while a local AI model is loaded by `oculus-models`
(`com.oculusdesktop.Models1` on the session bus): the model's name and the device it runs on, with a link to
System Settings → AI. It is hidden when nothing is loaded, and models unload by themselves when idle.

    meson setup build && ninja -C build
