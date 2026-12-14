import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

CHECK = Path(__file__).with_name("check_chat_views.py")


class ChatViewCheckTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.repo = Path(directory.name)
        subprocess.run(["git", "init", "--quiet", str(self.repo)], check=True)
        self.allowlist = self.repo / "allowlist.json"
        self.allowlist.write_text(json.dumps({"app": ["Sources/Legacy.swift:LegacyTranscript"]}))

    def track(self, path, source):
        file = self.repo / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(source, encoding="utf-8")
        subprocess.run(["git", "-C", str(self.repo), "add", "--", path], check=True)

    def scan(self):
        return subprocess.run(
            [sys.executable, str(CHECK), "--repo", str(self.repo), "--app", "app", "--allowlist", str(self.allowlist)],
            capture_output=True,
            text=True,
            check=False,
        )

    def test_flags_new_view_beside_an_allowlisted_view(self):
        self.track(
            "Sources/Legacy.swift",
            """\
struct LegacyTranscript: View {}
struct NewChatView: View {
    var body: some View { ScrollView { Text("Hello") } }
}
""",
        )
        result = self.scan()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Sources/Legacy.swift:2: NewChatView:", result.stdout)
        self.assertNotIn("LegacyTranscript:", result.stdout)

    def test_passes_allowlist_and_shared_kit_composition(self):
        self.track("Sources/Legacy.swift", "struct LegacyTranscript: View {}\n")
        self.track(
            "Sources/Host.swift",
            """\
import AgentChatKit
struct FeatureTranscript<Footer: View>: View {
    var body: some View {
        ChatView(messages: messages) { footer }
    }
}
// struct CommentChat: View {}
struct TransportChat: Sendable {}
""",
        )
        self.track("Tests/Fixture.swift", "struct TestChat: View {}\n")
        result = self.scan()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_flags_jsx_and_requires_exact_allowlisted_path(self):
        self.track("Sources/Copy.swift", "struct LegacyTranscript: View {}\n")
        self.track(
            "src/Chat.tsx",
            "export const MessageComposer = ({ draft }) => <textarea />;\n"
            "export const ChatTranscript = (): React.JSX.Element => <section />;\n"
            "export const ContactChatView: React.FC<{ onSend: () => void }> = memo(() => <div />);\n"
            "export function MessageRow<T>(props: Props<T>) { return <div />; }\n",
        )
        result = self.scan()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Sources/Copy.swift:1: LegacyTranscript:", result.stdout)
        self.assertIn("src/Chat.tsx:1: MessageComposer:", result.stdout)
        self.assertIn("src/Chat.tsx:2: ChatTranscript:", result.stdout)
        self.assertIn("src/Chat.tsx:3: ContactChatView:", result.stdout)
        self.assertIn("src/Chat.tsx:4: MessageRow:", result.stdout)


if __name__ == "__main__":
    unittest.main()
