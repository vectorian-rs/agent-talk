"""Exercise the installed Port helper with a deliberately undrained pipe."""
import os
from pathlib import Path
import select
import subprocess
import sys
import threading
import time

if len(sys.argv) == 1:
    Path('started').touch()
    threading.Thread(target=lambda: os.write(1, b'x' * 2_000_000), daemon=True).start()
    time.sleep(0.7)
    Path('late').touch()
    sys.exit()

for disconnect in (False, True):
    with subprocess.Popen([sys.argv[1], '5000' if disconnect else '350', 'merge',
                           sys.executable, __file__], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as helper:
        try:
            assert select.select([helper.stdout], [], [], 2)[0]
            assert Path('started').exists()
            time.sleep(0.1)  # let the undrained pipe fill
            if disconnect:
                helper.stdin.close()
            time.sleep(0.75)
            assert not Path('late').exists(), 'child continued with stalled output'
            assert helper.poll() == 1, 'stalled transport did not fail promptly'
            assert helper.stdout.read(), 'no output pressure'
        finally:
            helper.stdout.close()
            Path('started').unlink(missing_ok=True)
