# Built only for `meson test`
src = meson.project_source_root() / 'src'

test_schemas = custom_target(
    'test-ai-schema',
    input: 'schemas' / 'com.oculusdesktop.ai.gschema.xml',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', meson.current_source_dir() / 'schemas'],
    build_by_default: false,
)

indicator_test = executable(
    'test-indicator',
    'IndicatorTest.vala',
    src / 'Indicator.vala',
    src / 'Service.vala',
    src / 'PopoverWidget.vala',
    config_file,
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        dependency('gobject-2.0'),
        dependency('json-glib-1.0'),
        dependency('granite-7'),
        dependency('gtk4'),
        wingpanel_dep
    ],
    build_by_default: false,
)

# The test stands in for the model service on the session bus, so it only runs on a bus of its own
dbus_run_session = find_program('dbus-run-session', required: false)
if dbus_run_session.found()
    test('indicator', dbus_run_session,
        args: ['--', indicator_test],
        env: ['GSETTINGS_BACKEND=memory', 'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir()],
        depends: [indicator_test, test_schemas],
    )
endif
