import sys
import dmgbuild

app, output, background = sys.argv[1:]
dmgbuild.build_dmg(output, "Skyfade", settings={
    "files": [app],
    "symlinks": {"Applications": "/Applications"},
    "format": "UDZO",
    "size": "48m",
    "background": background,
    "window_rect": ((180, 180), (600, 365)),
    "icon_locations": {"Skyfade.app": (159, 191), "Applications": (441, 191)},
    "icon_size": 90,
    "text_size": 13,
    "show_toolbar": False,
    "show_status_bar": False,
    "show_sidebar": False,
    "show_pathbar": False,
})
