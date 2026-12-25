#!/usr/bin/env python3
"""Run the Debug app's shortcut regression in a macOS GUI session."""

import os
from pathlib import Path
import subprocess
import tempfile


def main():
    root = Path(__file__).resolve().parent.parent
    executable = (root / ".build/DerivedData/Build/Products/Debug"
                  / "FinderWand-Dev.app/Contents/MacOS/FinderWand-Dev")
    if not executable.is_file():
        raise SystemExit("先执行 ./scripts/build.sh Debug")
    with tempfile.TemporaryDirectory(prefix="finderwand-shortcuts-") as directory:
        fixture = Path(directory) / "main.sh"
        original = "#!/bin/bash\n# shortcut fixture\n"
        fixture.write_text(original, encoding="utf-8")
        env = {**os.environ, "FW_SETTINGS_SMOKE_TEST": str(fixture)}
        try:
            result = subprocess.run([str(executable)], env=env, timeout=30,
                                    capture_output=True, text=True)
        except subprocess.TimeoutExpired:
            raise SystemExit("设置快捷键自检超时。请确认 macOS 图形会话可用。") from None
        if result.returncode or "FW_SETTINGS_SMOKE_PASS" not in result.stdout.splitlines():
            raise SystemExit(result.stderr.strip() or f"设置快捷键自检未通过 ({result.returncode})")
        if fixture.read_text(encoding="utf-8") != original:
            raise SystemExit("不保存退出后，测试插件文件内容发生变化")
    print("设置快捷键自检通过（粘贴、关闭、退出与未保存保护）")


if __name__ == "__main__":
    main()
