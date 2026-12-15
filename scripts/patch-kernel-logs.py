#!/usr/bin/env python3
"""Quiet harmless display log noise in the msm DRM driver.

Two messages make every boot look like a display failure even though the
panel is cleanly re-initialised on the first commit:

  * dpu_kms_splash_stop_ctl(): the bootloader's timing engine is given 200 ms
    to go idle; when it does not, CTL0 is left alone and the first commit
    re-programs the pipeline anyway.  Log that at DPU_DEBUG instead of
    DPU_ERROR, and log the "bootloader display stopped/NOT stopped" line at
    debug level too (the running/keeping-it lines stay as DRM_INFO).
  * dsi_err_worker(): a lone DSI FIFO report (DSI_ERR_STATE_FIFO, status=0x4)
    during the first modeset is spurious.  Keep pr_err for every other error
    state and log FIFO-only reports at debug level.

usage: patch-kernel-logs.py /path/to/pad2-linux
"""
import pathlib
import sys


def replace_once(text, old, new, name):
    if text.count(old) != 1:
        sys.exit(f"patch-kernel-logs: expected exactly one occurrence in {name}: "
                 f"{old.splitlines()[0]!r} (found {text.count(old)})")
    return text.replace(old, new, 1)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    root = pathlib.Path(sys.argv[1])
    dpu_path = root / "drivers/gpu/drm/msm/disp/dpu1/dpu_kms.c"
    dsi_path = root / "drivers/gpu/drm/msm/dsi/dsi_host.c"
    dpu = dpu_path.read_text()
    dsi = dsi_path.read_text()

    DPU_OLD = ('\tif (running) {\n'
               '\t\tDPU_ERROR("splash: timing engines did not stop, leaving ctl_%d alone\\n",\n'
               '\t\t\t  ctl->idx - CTL_0);\n'
               '\t\treturn false;\n'
               '\t}\n')
    DPU_NEW = ('\tif (running) {\n'
               '\t\tDPU_DEBUG("splash: timing engines did not stop, leaving ctl_%d alone\\n",\n'
               '\t\t\t  ctl->idx - CTL_0);\n'
               '\t\treturn false;\n'
               '\t}\n')
    STOP_OLD = '\tDRM_INFO("bootloader display %s\\n", stopped ? "stopped" : "NOT stopped");\n'
    STOP_NEW = '\tDPU_DEBUG("bootloader display %s\\n", stopped ? "stopped" : "NOT stopped");\n'
    DSI_OLD = '\tpr_err_ratelimited("%s: status=%x\\n", __func__, status);\n'
    DSI_NEW = ('\tif (status & ~DSI_ERR_STATE_FIFO)\n'
               '\t\tpr_err_ratelimited("%s: status=%x\\n", __func__, status);\n'
               '\telse\n'
               '\t\tpr_debug_ratelimited("%s: status=%x (FIFO only)\\n", __func__, status);\n')

    if DPU_NEW in dpu and STOP_NEW in dpu and DSI_NEW in dsi:
        print("patch-kernel-logs: already patched, nothing to do")
        return

    dpu = replace_once(dpu, DPU_OLD, DPU_NEW, str(dpu_path))
    dpu = replace_once(dpu, STOP_OLD, STOP_NEW, str(dpu_path))
    dsi = replace_once(dsi, DSI_OLD, DSI_NEW, str(dsi_path))
    dpu_path.write_text(dpu)
    dsi_path.write_text(dsi)
    print("patch-kernel-logs: splash stop + bootloader display lines -> debug")
    print("patch-kernel-logs: DSI FIFO-only err_worker report -> debug")


if __name__ == "__main__":
    main()
