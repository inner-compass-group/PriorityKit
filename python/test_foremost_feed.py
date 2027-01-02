"""The helper's own tests (SDK 1.19: F16, the protocol number). Made-up tasks only.

    python3 test_foremost_feed.py            the tests, then the planted fault, which a test must catch
    FOREMOST_CHECK=.build/debug/foremost-check python3 test_foremost_feed.py      the same lists also go to the Swift checker

Plant: OFP_PLANT_WIRE_ANYPROTOCOL (a list for a newer protocol is stamped as protocol 1).
"""
import json, os, subprocess, sys, tempfile, unittest

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import foremost_feed as ff  # noqa: E402

AT = "2027-01-15T08:00:00Z"
BASE = {"format": "priority-feed-v1", "app": "Songs", "written": AT, "open": 1, "items": [{"id": "a", "title": "Write the bridge", "priority": 3}]}
F16 = "F16: protocolVersion must be 1"


class Protocol(unittest.TestCase):
    def test_F16_a_list_for_a_newer_protocol_is_never_stamped_as_protocol_1(self):
        """Plant: OFP_PLANT_WIRE_ANYPROTOCOL."""
        self.assertEqual(ff.problems({**BASE, "protocolVersion": 1}), [])
        self.assertEqual(ff.problems(BASE), [])
        for newer in (2, 7, 2.0, "2", True, 0):
            with self.subTest(newer=newer):
                self.assertIn(F16, ff.problems({**BASE, "protocolVersion": newer}))
        # Never a lower number written over a higher one, also for a caller that skips the check.
        for newer in (2, 7, 2.0):
            self.assertEqual(ff.stamped({**BASE, "protocolVersion": newer}, now=1)["protocolVersion"], newer)
        self.assertEqual(ff.stamped(BASE, now=1)["protocolVersion"], 1)

    def test_F16_the_file_of_a_newer_protocol_is_left_exactly_as_it_was(self):
        """Plant: OFP_PLANT_WIRE_ANYPROTOCOL."""
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "Songs priorities.json")
            text = json.dumps({**BASE, "protocolVersion": 2, "wordFromLater": {"kept": [1, 2, 3]}})
            with open(p, "w") as f:
                f.write(text)
            self.assertIn(F16, ff.stamp(p))
            with open(p) as f:
                self.assertEqual(f.read(), text)

    def test_the_swift_checker_says_the_same(self):
        checker = os.environ.get("FOREMOST_CHECK")
        if not checker:
            self.skipTest("FOREMOST_CHECK is not set")
        with tempfile.TemporaryDirectory() as d:
            for n, want in ((1, False), (2, True)):
                p = os.path.join(d, "Songs priorities.json")
                with open(p, "w") as f:
                    json.dump(ff.stamped({**BASE, "protocolVersion": n}, now=1), f)
                said = subprocess.run([checker, p], capture_output=True, text=True).stdout
                self.assertEqual(F16 in said, want, said)


if __name__ == "__main__":
    ok = unittest.main(exit=False, argv=sys.argv[:1]).result.wasSuccessful()
    if not ok:
        sys.exit(1)
    plant = "OFP_PLANT_WIRE_ANYPROTOCOL"
    r = subprocess.run([sys.executable, "-I", os.path.abspath(__file__), "Protocol"], env={**{k: v for k, v in os.environ.items() if k != "FOREMOST_CHECK"}, plant: "1", "PLANTED": "1"}, capture_output=True, text=True) if "PLANTED" not in os.environ else None
    if r is not None:
        caught = sorted(set(__import__("re").findall(r"(?:FAIL|ERROR): (test_\w+)", r.stderr)))
        print(f"{plant}: " + ("caught by " + ", ".join(caught) if caught else "NOT CAUGHT"))
        sys.exit(0 if caught else 1)
