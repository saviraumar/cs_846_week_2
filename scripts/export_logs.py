import json, os
from pathlib import Path
LOG_SRC = Path("logs/app.log")
OUT_JSON = Path("logs/logs.json")
OUT_MD = Path("logs/logs.md")
def load_lines():
    if not LOG_SRC.exists():
        print("No log file")
        return []
    with LOG_SRC.open("r") as f:
        lines = []
        for line in f:
            try:
                obj = json.loads(line)
            except Exception:
                # fallback: try to recover JSON substring
                try:
                    idx = line.index("{")
                    obj = json.loads(line[idx:])
                except Exception:
                    obj = {"raw": line.strip()}
            lines.append(obj)
        return lines

def main():
    lines = load_lines()
    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(lines, indent=2, default=str))
    # Markdown export
    md = ["# Application Logs",""]
    for e in lines:
        ts = e.get("asctime") or e.get("timestamp") or ""
        lvl = e.get("levelname") or e.get("level") or ""
        msg = e.get("message") or e.get("msg") or ""
        md.append(f"- **{ts}** `{lvl}`: {msg}  ")
        # dump extra fields
        extra = {k:v for k,v in e.items() if k not in ("asctime","levelname","message","msg")}
        if extra:
            md.append(f"  - details: `{json.dumps(extra, default=str)}`")
    OUT_MD.write_text("\n".join(md))
    print("Exported logs to", OUT_JSON, OUT_MD)

if __name__ == "__main__":
    main()