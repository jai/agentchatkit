#!/usr/bin/env python3
"""Flag app-owned chat UI candidates in an app's Git checkout."""

import argparse
import json
import re
import subprocess
from pathlib import Path, PurePosixPath

# A view can delegate its surface to the matching kit control. Shared leaf views
# (for example MarkdownText inside a custom transcript) do not exempt a surface.
SURFACES = (
    (r"(?:Message|Chat)(?:Bubble|Row)$", ("SessionBubble",)),
    (r"(?:Composer|ComposeBox|QuickChatWindow)$", ("SessionComposer",)),
    (
        r"(?:QueuedRepl(?:y|ies)(?:Row|View)?|ReplyQueue|QueueStrip)$",
        ("ThreadQueuedReplies", "LiveQueuedReplies", "QueuedReplyRow"),
    ),
    (
        r"(?:Delivery(?:Status|Ticks)(?:Line|View)?|ReplyStatus(?:Line|View)?)$",
        ("SentReplyStatus", "LiveReplyStatus", "DeliveryTicksLine"),
    ),
    (
        r"(?:ThreadQuestion(?:Card|View)?|(?:Live)?QuestionCard|QuestionAnswerControls|QuestionsDeckView)$",
        ("ThreadQuestion", "LiveQuestionView"),
    ),
    (r"ScreenshotStrip$", ("SentScreenshotStrip", "LiveScreenshotStrip")),
    (r"(?:ChatHistory|ChatThread(?:List|Row)|FeedbackThreadRow)$", ("ChatThreadList", "ChatThreadRow")),
    (
        r"(?:ChatStatus(?:Line|Bar|Mark)?|AskStatus(?:Line|Bar|Mark)?|ConversationUpdatingNote)$",
        ("ChatStatusLine", "ChatAgentStateLine", "ChatWorkingLine"),
    ),
    (r"ChatCostLine$", ("ChatCostLine",)),
    (
        r"(?:Chat(?:View|Screen|Panel|Window|Body)?|Conversation(?:View|Screen|Panel)?|Transcript(?:View|Screen|Panel)?)$",
        ("ChatView", "FeedbackRequestsView"),
    ),
)
SWIFT_VIEW = re.compile(
    r"\bstruct\s+(?P<name>\w+)(?:\s*<[^{}]+>)?\s*:"
    r"[^{}]*?\b(?:SwiftUI\.|ExpoSwiftUI\.)?View\b[^{}]*\{"
)
# In component files, match PascalCase declarations by name. Checking the
# assignment prefix also covers typed functions, memo and forwardRef wrappers.
JSX_COMPONENT = re.compile(
    r"^[ \t]*(?:export\s+(?:default\s+)?)?(?:async\s+)?"
    r"(?:function\s+(?P<function>[A-Z]\w*)\b|"
    r"const\s+(?P<binding>[A-Z]\w*)[ \t]*(?::|=))",
    re.MULTILINE,
)
# Preserve line numbers while masking comments, strings and their braces.
NON_CODE = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|"(?:\\.|[^"\\\n])*"')
BRACE = re.compile(r"[{}]")
IGNORED_DIRS = {"__tests__", "fixtures", "test", "tests", "vendor", "node_modules"}


def swift_body(source, start):
    depth = 1
    for brace in BRACE.finditer(source, start):
        depth += 1 if brace[0] == "{" else -1
        if depth == 0:
            return source[start : brace.start()]
    return ""


def candidates(path, source):
    source = NON_CODE.sub(lambda match: "\n" * match[0].count("\n") + " ", source)
    swift = path.suffix == ".swift"
    for declaration in (SWIFT_VIEW if swift else JSX_COMPONENT).finditer(source):
        name_group = "name" if swift else declaration.lastgroup
        name = declaration[name_group]
        for pattern, controls in SURFACES:
            if not re.search(pattern, name):
                continue
            if swift:
                body = swift_body(source, declaration.end())
                if any(control != name and re.search(rf"\b{control}\s*(?:\(|\{{)", body) for control in controls):
                    break
            yield name, source.count("\n", 0, declaration.start(name_group)) + 1
            break


def source_paths(root):
    prefix = subprocess.check_output(["git", "-C", str(root), "rev-parse", "--show-prefix"])
    if prefix.strip():
        raise ValueError("--repo must point to the root of the app checkout")
    result = subprocess.check_output(["git", "-C", str(root), "ls-files", "-z"])
    for filename in dict.fromkeys(result.decode().split("\0")):
        path = PurePosixPath(filename)
        if path.suffix not in {".swift", ".tsx", ".jsx"}:
            continue
        if any(part.lower() in IGNORED_DIRS or part.endswith("Tests") for part in path.parts[:-1]):
            continue
        if path.name.endswith((".test.tsx", ".spec.tsx", ".test.jsx", ".spec.jsx")):
            continue
        if (root / path).is_file() and not (root / path).is_symlink():
            yield path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, required=True, help="path to the app checkout")
    parser.add_argument("--app", required=True, help="app key in chat_view_allowlist.json")
    parser.add_argument("--allowlist", type=Path, default=Path(__file__).with_name("chat_view_allowlist.json"))
    args = parser.parse_args()

    try:
        allowlist = json.loads(args.allowlist.read_text(encoding="utf-8"))[args.app]
        if not isinstance(allowlist, list) or not all(isinstance(entry, str) and ":" in entry for entry in allowlist):
            raise ValueError("expected a list of path:Symbol strings")
        legacy = set(allowlist)
        findings = []
        for path in source_paths(args.repo):
            for name, line in candidates(path, (args.repo / path).read_text(encoding="utf-8")):
                if f"{path}:{name}" not in legacy:
                    findings.append(f"{path}:{line}: {name}: use AgentChatKit for chat UI or review this candidate")
        if findings:
            print("\n".join(findings))
        return int(bool(findings))
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(2, f"chat view check configuration or input error: {error}\n")


if __name__ == "__main__":
    raise SystemExit(main())
