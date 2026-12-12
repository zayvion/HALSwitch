"""Finder layout in points, paired with DrawInstaller.swift."""

format = "UDZO"
files = [defines["app"]]
symlinks = {"Applications": "/Applications"}
background = defines["background"]
window_rect = ((160, 160), (640, 400))
icon_size = 112
text_size = 13
icon_locations = {
    "HALSwitch.app": (156, 212),
    "Applications": (484, 212),
}
