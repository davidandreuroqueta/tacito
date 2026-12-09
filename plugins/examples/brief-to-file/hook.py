import json
import os
import sys

envelope = json.load(sys.stdin)
with open(os.path.join(envelope["state_dir"], "brief.txt"), "w", encoding="utf-8") as f:
    f.write(envelope["data"].get("text", ""))
print(json.dumps({"ok": True}))
