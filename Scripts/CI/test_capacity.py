"""Offline cases for the main release queue and local evidence."""
from datetime import datetime, timezone
import json
import os
import subprocess
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import capacity
import capacity_local
import capacity_policy as policy


START = datetime(2026, 1, 1, tzinfo=timezone.utc)


def job(name, state="success", attempt=1):
    ran = state in ("success", "failure")
    return dict(name=name, id=42, head_sha="a", run_id=10, run_attempt=attempt,
                status="queued" if state is None else "completed", conclusion=state,
                runner_id=1 if ran else 0, runner_name="vm" if ran else "",
                labels=["macos-26" if name == policy.CORE else "xcode-27"],
                created_at=START.isoformat(), completed_at="2026-01-01T00:15:01Z",
                steps=[dict(name="Require all applicable checks", conclusion=state)] if ran else [])


def annotation(_):
    return [dict(annotation_level="failure", message=policy.UNASSIGNED)]


class CapacityTests(unittest.TestCase):
    def setUp(self):
        self.run = dict(id=10, head_sha="a", run_attempt=1)
        self.jobs = [job(policy.DOCS), job(policy.CORE), job("Apple / mac"),
                     job("Apple / phone", None), job("Apple / pad", None)]

    def assess(self, seconds=900, notes=annotation):
        return policy.assess(self.run, self.jobs, notes, START.timestamp() + seconds)

    def test_15_minutes_is_one_wait_even_with_two_queues(self):
        with self.assertRaises(ValueError):
            self.assess(899)
        seconds, missed = self.assess()
        self.assertEqual(seconds, 900)
        self.assertEqual({j["name"] for j in missed}, {"Apple / phone", "Apple / pad"})

    def test_swift_queue_before_platforms_and_confirmed_unassigned(self):
        self.jobs = [job(policy.DOCS), job(policy.CORE, None)]
        self.assertEqual(self.assess()[0], 900)
        self.jobs = [job(policy.DOCS), job(policy.CORE, "cancelled"), job(policy.GATE, "failure")]
        self.assertEqual(self.assess()[0], 901)
        with self.assertRaises(ValueError):
            self.assess(notes=lambda _: [])

    def test_running_and_failed_work_cannot_be_waived(self):
        for change in ({"status": "in_progress", "runner_id": 4}, {"steps": [{}]},
                       {"conclusion": "failure"}, {"conclusion": "timed_out"}, {"head_sha": "b"}):
            with self.subTest(change=change), patch.dict(self.jobs[-1], change), self.assertRaises(ValueError):
                self.assess()
        self.jobs.append(job("Apple / phone", "failure", attempt=0))
        with self.assertRaises(ValueError):
            self.assess()

    def test_release_requires_a_main_push_of_the_local_candidate(self):
        identity = dict(head="a", base="a", tree="tree")
        run = dict(self.run, path=".github/workflows/apple.yml", event="push", head_branch="main",
                   head_repository={"full_name": capacity.REPO})
        jobs = dict(total_count=len(self.jobs), jobs=self.jobs)
        with patch("capacity.candidate", return_value=identity), patch("capacity.verify", return_value={}), \
                patch("capacity.api", side_effect=[run, jobs, {"object": {"sha": "a"}}]), \
                patch("builtins.print"):
            capacity.review(10)
        for change in ({"event": "pull_request"}, {"head_sha": "b"}, {"head_branch": "test"}):
            with self.subTest(change=change), patch("capacity.candidate", return_value=identity), \
                    patch("capacity.verify", return_value={}), patch("capacity.api", return_value=dict(run, **change)), \
                    self.assertRaises(ValueError):
                capacity.review(10)

    def test_local_evidence_must_match_clean_identity_and_logs(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "local.json"
            directory = Path(temp) / "local-test"
            directory.mkdir()
            identity = dict(head="a", tree="tree", base="base")
            with patch.object(capacity_local, "MARKERS", {"core": ["passed"]}):
                log = directory / "core.log"
                log.write_text("passed")
                record = dict(identity, folder=directory.name, checks=capacity_local.inspect(directory))
                path.write_text(json.dumps(record))
                capacity_local.verify(identity, path)
                for key in identity:
                    with self.assertRaises(ValueError):
                        capacity_local.verify(dict(identity, **{key: "new"}), path)
                log.write_text("passed but changed")
                with self.assertRaises(ValueError):
                    capacity_local.verify(identity, path)

    def test_local_run_failure_invalidates_the_previous_receipt(self):
        identity = dict(head="a", tree="tree", base="base")
        here = Path.cwd()
        with tempfile.TemporaryDirectory() as temp, patch("capacity_local.candidate", return_value=identity), \
                patch("capacity_local.git", return_value="ignored"), patch("builtins.print"), \
                patch("capacity_local.subprocess.run", side_effect=subprocess.CalledProcessError(1, "test")):
            os.chdir(temp)
            try:
                path = Path(".builds/ci-evidence/local.json")
                path.parent.mkdir(parents=True)
                path.write_text("old")
                with self.assertRaises(subprocess.CalledProcessError):
                    capacity_local.collect()
                self.assertFalse(path.exists())
            finally:
                os.chdir(here)
