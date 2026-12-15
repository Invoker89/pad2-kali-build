#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Make panel-novatek-nt36532 power-cycle a panel the bootloader left on.

The driver treats a panel that is already out of reset at probe time as
"inherited": nt36532_prepare() takes the regulator references and returns,
and nt36532_enable() marks the panel as powered on *before* calling the init
sequence, so csot_init_sequence() skips its whole `if (!pinfo->is_powered_on)`
block. Only PPS, the B2/B3 timing family and display-on are sent.

That is not enough on caihong: the bootloader runs the panel at its own
timing family and DSC setup, and the skipped block is exactly the part that
re-programs the panel's DSC decoder (0x90 0x03, 0x91 ..., 0x92 0x10 0xf0,
0x9d 0x01, "Refresh DSC"). Inheriting that state shows up as noise and bands
across the whole panel until the panel is power-cycled by hand:

    xrandr --output DSI-1 --off; sleep 1; xrandr --output DSI-1 --auto

which makes the driver take the normal prepare/enable path and fixes the
picture. Do the same power cycle in prepare() instead, so the first commit
after boot already has a cleanly initialised panel.

The new behaviour is behind the module parameter full_init_on_inherit=1 so
the old path can be restored from the command line:
    panel_novatek_nt36532.full_init_on_inherit=0

usage: patch-nt36532.py drivers/gpu/drm/panel/panel-novatek-nt36532.c
"""

import sys

PARAM = """/*
 * caihong: a panel the bootloader left running is power-cycled before its
 * first init (see nt36532_prepare()). The inherited state carries the
 * bootloader's timing family and DSC setup, and taking it over as-is shows
 * up as noise and bands across the panel.
 */
static bool full_init_on_inherit = true;
module_param(full_init_on_inherit, bool, 0644);
MODULE_PARM_DESC(full_init_on_inherit,
\t\t "Power-cycle a panel the bootloader left running (default: 1)");

#define DSI_NUM_MIN\t1
"""

OLD_PREPARE = """\tif (pinfo->splash_inherited) {
\t\t/* Supplies are already on; take references and skip reset. */
\t\tret = regulator_bulk_enable(ARRAY_SIZE(nt36532_supplies),
\t\t\t\t\t    pinfo->supplies);
\t\tif (ret < 0)
\t\t\tdev_err(panel->dev, "failed to enable regulators: %d\\n", ret);
\t\treturn ret;
\t}
"""

NEW_PREPARE = """\tif (pinfo->splash_inherited && full_init_on_inherit) {
\t\t/*
\t\t * caihong: the bootloader leaves the panel running with its own
\t\t * timing family and DSC configuration, and the inherited path in
\t\t * nt36532_enable() skips the init block that programs the panel's
\t\t * DSC decoder. Power the panel down and back up here, so enable()
\t\t * runs the same sequence as a cold boot. The panel is dark for the
\t\t * few milliseconds this takes, before the first commit replaces
\t\t * the bootloader splash.
\t\t */
\t\tgpiod_set_value_cansleep(pinfo->reset_gpio, 0);
\t\t/*
\t\t * Balance the regulator core's count first: the bootloader left
\t\t * the rails on without an enable from this kernel, so a bare
\t\t * disable() would trip "unbalanced disables for vsn_5p5" (and
\t\t * "Failed to disable vsn: -EIO") from the regulator core.
\t\t */
\t\tret = regulator_bulk_enable(ARRAY_SIZE(nt36532_supplies),
\t\t\t\t\t    pinfo->supplies);
\t\tif (ret < 0) {
\t\t\tdev_err(panel->dev, "failed to enable regulators: %d\\n",
\t\t\t\tret);
\t\t\treturn ret;
\t\t}
\t\tregulator_bulk_disable(ARRAY_SIZE(nt36532_supplies),
\t\t\t\t       pinfo->supplies);
\t\tmsleep(20);
\t\tret = regulator_bulk_enable(ARRAY_SIZE(nt36532_supplies),
\t\t\t\t\t    pinfo->supplies);
\t\tif (ret < 0) {
\t\t\tdev_err(panel->dev, "failed to enable regulators: %d\\n",
\t\t\t\tret);
\t\t\treturn ret;
\t\t}
\t\tmsleep(20);
\t\tnt36532_reset(pinfo);
\t\tpinfo->splash_inherited = false;
\t\tpinfo->is_powered_on = false;
\t\tdev_info(panel->dev,
\t\t\t "power-cycled the inherited panel for a full init\\n");
\t\treturn 0;
\t}

\tif (pinfo->splash_inherited) {
\t\t/* Supplies are already on; take references and skip reset. */
\t\tret = regulator_bulk_enable(ARRAY_SIZE(nt36532_supplies),
\t\t\t\t\t    pinfo->supplies);
\t\tif (ret < 0)
\t\t\tdev_err(panel->dev, "failed to enable regulators: %d\\n", ret);
\t\treturn ret;
\t}
"""


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    path = sys.argv[1]
    with open(path, encoding="utf-8") as f:
        text = f.read()

    if "full_init_on_inherit" in text:
        print("patch-nt36532: already patched, nothing to do")
        return

    for needle in ("#define DSI_NUM_MIN\t1\n", OLD_PREPARE):
        if needle not in text:
            sys.exit(f"patch-nt36532: cannot find expected text in {path}: "
                     f"{needle.splitlines()[0]!r}")

    if text.count("#define DSI_NUM_MIN\t1\n") != 1:
        sys.exit("patch-nt36532: DSI_NUM_MIN appears more than once")

    text = text.replace("#define DSI_NUM_MIN\t1\n", PARAM, 1)
    text = text.replace(OLD_PREPARE, NEW_PREPARE, 1)

    with open(path, "w", encoding="utf-8") as f:
        f.write(text)

    print("patch-nt36532: power-cycle an inherited panel in prepare()")
    print("patch-nt36532: parameter full_init_on_inherit (default 1)")


if __name__ == "__main__":
    main()
