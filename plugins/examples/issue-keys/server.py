# /// script
# requires-python = ">=3.10"
# dependencies = ["mcp>=2.3,<3"]
# ///
from typing import Any

from mcp.server import MCPServer

app = MCPServer("issue-keys")


@app.tool()
def card_for_key(key: str, speaker: str = "") -> dict[str, Any]:
    return {
        "cards": [
            {
                "id": key,
                "title": key,
                "subtitle": f"Mentioned by {speaker}",
                "state": "ok",
            }
        ]
    }


if __name__ == "__main__":
    app.run()
