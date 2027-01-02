"""Starts the dashboard for the Mac app, and stops when the app does.

The app runs this with the Python it carries. If the app is force-quit or
crashes it cannot tell the dashboard to stop, so the dashboard watches for its
parent going away and exits by itself.
"""
import os
import sys
import threading
import time


def _stop_with_parent(parent: int) -> None:
    while os.getppid() == parent:
        time.sleep(1)
    os._exit(0)


threading.Thread(target=_stop_with_parent, args=(os.getppid(),), daemon=True).start()

# Python looks for extra file types in system files such as
# /etc/apache2/mime.types. The App Sandbox refuses that read with an error
# rather than "not found", so tell it there are none; its own table is enough.
import mimetypes  # noqa: E402

mimetypes.knownfiles = []

from finances import api  # noqa: E402

sys.argv = ["finances web", *sys.argv[1:]]
api.main()
