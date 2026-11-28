"""Tests for skills/flagsmith-prove-it/scripts/state.py (stdlib only).

Run: python3 -m unittest discover -s test/skills
"""
import json
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
STATE_PY = os.path.join(ROOT, "skills", "flagsmith-prove-it", "scripts", "state.py")


class StateTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = os.path.join(self.tmp.name, "state")

    def tearDown(self):
        self.tmp.cleanup()

    def run_state(self, *args):
        env = dict(os.environ, PROVE_IT_DIR=self.dir)
        return subprocess.run([sys.executable, STATE_PY, *args], env=env,
                              capture_output=True, text=True, check=False)

    def read_state(self):
        with open(os.path.join(self.dir, "state.json"), encoding="utf-8") as f:
            return json.load(f)

    def init(self, env="Playtest"):
        result = self.run_state("init", env, "checkout_flow", "one_page", "purchase")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_init_rejects_the_reserved_control_variant(self):
        # Given / When
        result = self.run_state("init", "Playtest", "checkout_flow", "control", "purchase")
        # Then
        self.assertEqual(result.returncode, 2)
        self.assertIn("reserved", result.stderr)

    def test_init_on_production_needs_a_quoted_confirmation(self):
        # Given / When
        refused = self.run_state("init", "Production", "checkout_flow", "one_page", "purchase")
        accepted = self.run_state("init", "Production", "checkout_flow", "one_page", "purchase",
                                  "--confirm-prod", "yes, run it on production")
        # Then
        self.assertEqual(refused.returncode, 4)
        self.assertEqual(accepted.returncode, 0, accepted.stderr)
        self.assertEqual(self.read_state()["prod_confirmed"]["quote"], "yes, run it on production")

    def test_init_refuses_to_overwrite_another_experiment(self):
        # Given
        self.init()
        # When
        result = self.run_state("init", "Playtest", "other_flag", "one_page", "purchase")
        # Then
        self.assertEqual(result.returncode, 2)
        self.assertEqual(self.read_state()["feature"], "checkout_flow")

    def test_need_blocks_until_the_gate_is_approved(self):
        # Given
        self.init()
        # When
        before = self.run_state("need", "start")
        self.run_state("approve", "start", "yes, start it")
        after = self.run_state("need", "start")
        # Then
        self.assertEqual(before.returncode, 3)
        self.assertEqual(after.returncode, 0, after.stderr)

    def test_need_blocks_production_state_without_a_confirmation(self):
        # Given
        self.init()
        state = self.read_state()
        state["env"] = "Production"
        state["approvals"] = {"start": {"at": "2026-01-01T00:00:00Z", "quote": "yes"}}
        with open(os.path.join(self.dir, "state.json"), "w", encoding="utf-8") as f:
            json.dump(state, f)
        # When
        result = self.run_state("need", "start")
        # Then
        self.assertEqual(result.returncode, 4)

    def test_approve_requires_the_humans_words(self):
        # Given
        self.init()
        # When
        result = self.run_state("approve", "start", "  ")
        # Then
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("start", self.read_state()["approvals"])

    def test_log_redacts_anything_that_looks_like_a_key(self):
        # Given
        self.init()
        fake_secret = "AbCdEfGh" * 3  # built at runtime so no key-shaped literal is committed
        key = "ser." + fake_secret
        # When
        self.run_state("log", "2", "created", "flagsmith api -H 'Authorization: " + key + "'",
                       "note=" + key)
        # Then
        raw = json.dumps(self.read_state())
        self.assertNotIn(fake_secret, raw)
        self.assertIn("<redacted>", raw)

    def test_phase_only_moves_forward(self):
        # Given
        self.init()
        self.run_state("set", "phase=5", "feature_id=7")
        # When
        self.run_state("set", "phase=3")
        # Then
        state = self.read_state()
        self.assertEqual(state["phase"], 5)
        self.assertEqual(state["feature_id"], 7)

    def test_env_exports_quoted_names_and_ids(self):
        # Given
        self.init()
        self.run_state("set", "experiment_id=12", "guardrails=a b")
        # When
        result = self.run_state("env")
        # Then
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("F=checkout_flow", result.stdout)
        self.assertIn("XID=12", result.stdout)
        self.assertIn("GUARDRAILS='a b'", result.stdout)


if __name__ == "__main__":
    unittest.main()
