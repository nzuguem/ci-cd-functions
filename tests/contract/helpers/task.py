"""Contract fixture: drives lib/cicdfn.py from the command line, the same way
task.bash drives lib/common.sh. Usage: task.py <action> [args...]"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib"))
import cicdfn

action, args = sys.argv[1], sys.argv[2:]
if action == "info":
    cicdfn.log_info(" ".join(args))
elif action == "success":
    cicdfn.log_success(" ".join(args))
elif action == "warn":
    cicdfn.log_warn(" ".join(args))
elif action == "die":
    cicdfn.die(int(args[0]), " ".join(args[1:]))
elif action == "require":
    cicdfn.require_tool(args[0], args[1])
elif action == "output":
    cicdfn.set_output(args[0], args[1])
elif action == "run":
    cicdfn.run(*args)
elif action == "home":
    cicdfn.ensure_home()
    print(cicdfn.os.environ["HOME"])
else:
    cicdfn.die(cicdfn.EXIT_USAGE, f"unknown action: {action}")
