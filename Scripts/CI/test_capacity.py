"""Offline cases for the administrator's read-only capacity review."""
from datetime import datetime, timedelta, timezone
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


def job(name, attempt, index, state="success"):
    start = datetime(2026, 1, 1, tzinfo=timezone.utc) + timedelta(minutes=16 * (attempt - 1))
    ran = state in ("success", "failure")
    return dict(name=name, id=attempt * 100 + index, head_sha="a", run_id=10, run_attempt=attempt,
                status="completed", conclusion=state, runner_id=1 if ran else 0, runner_name="vm" if ran else "",
                labels=["macos-26" if name == policy.CORE else "xcode-27"], created_at=start.isoformat(),
                started_at=start.isoformat(), completed_at=(start + timedelta(minutes=15)).isoformat(),
                steps=[dict(name="Require all applicable checks", conclusion=state)] if ran else [])


def fixture(core=False):
    jobs = []
    for n in (1, 2):
        jobs.extend([job(policy.DOCS, n, 1), job(policy.GATE, n, 2, "failure"),
                     job(policy.CORE, n, 3, "cancelled" if core else "success")])
        jobs.extend(job(name, n, i, "skipped") for i, name in enumerate(sorted(policy.OPTIONAL), 4))
        if core:
            jobs.append(job(policy.MATRIX, n, 6, "skipped"))
        else:
            jobs.extend(job(name, n, i, "success" if i == 6 else "cancelled")
                        for i, name in enumerate(sorted(policy.APPS), 6))
    return jobs


def annotation(_):
    return [dict(annotation_level="failure", message=policy.UNASSIGNED)]


def gate(core=False):
    detail = "Swift=abandoned, platforms=skipped" if core else "Swift=success, platforms=abandoned"
    return f"Z Documentation=success, {detail} (required=true)\n##[error]Missing or unsuccessful required Apple checks"


class CapacityTests(unittest.TestCase):
    def setUp(self):
        self.run_record = dict(id=10, run_attempt=2, status="completed", conclusion="failure", head_sha="a",
                               head_branch="test", created_at="2026-01-01T00:00:00Z",
                               event="pull_request", path=".github/workflows/apple.yml",
                               head_repository={"full_name": capacity.REPO})
        self.jobs = fixture()

    def review(self, notes=annotation, log=gate()):
        return policy.assess(self.run_record, self.jobs, notes, lambda _: log)

    def test_parallel_queues_count_once(self):
        self.assertEqual(self.review(), (1800, [107, 108, 207, 208]))
        self.assertEqual(policy.wait_seconds([(0, 900, 1), (600, 1200, 2), (950, 1050, 3)]), 1200)

    def test_capacity_notice_alone_is_insufficient(self):
        self.jobs = fixture(core=True)
        notice = dict(annotation_level="notice", message=policy.NOTICE)
        self.assertEqual(self.review(lambda i: annotation(i) + [notice], gate(True)), (1800, [103, 203]))
        for notes in ([], [notice], annotation(0) + [dict(annotation_level="failure", message="cancelled by user")]):
            with self.assertRaises(ValueError):
                self.review(lambda _: notes, gate(True))
        with self.assertRaises(ValueError):
            self.review()

    def test_one_attempt_or_short_or_copied_wait(self):
        self.jobs = [j for j in self.jobs if j["run_attempt"] == 1]
        self.run_record["run_attempt"] = 1
        with self.assertRaises(ValueError):
            self.review()
        self.run_record["run_attempt"] = 2
        for end in ("2026-01-01T00:30:59Z", "2026-01-01T00:15:00Z"):
            self.jobs = fixture()
            for j in self.jobs:
                if j["id"] in (207, 208):
                    j["completed_at"] = end
            with self.assertRaises(ValueError):
                self.review()

    def test_only_zero_step_confirmed_unassigned_cancellations(self):
        for change in (dict(status="queued"), dict(runner_id=1), dict(runner_name="Mac"),
                       dict(steps=[{"conclusion": "failure"}]), dict(conclusion="failure"),
                       dict(conclusion="skipped"), dict(conclusion="timed_out"), dict(head_sha="b"),
                       dict(run_id=11), dict(labels=["self-hosted"]), dict(run_attempt=4),
                       dict(started_at=None), dict(completed_at=None)):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.jobs = fixture()
                next(j for j in self.jobs if j["id"] == 107).update(change)
                self.review()

    def test_deny_unrelated_failures_or_missing_jobs(self):
        for jid in (101, 103, 106, 201, 206):
            with self.subTest(job=jid), self.assertRaises(ValueError):
                self.jobs = fixture()
                next(j for j in self.jobs if j["id"] == jid)["conclusion"] = "failure"
                self.review()
        for jobs in (fixture()[1:], fixture() + [job("Other", 1, 9)], fixture() + fixture()[:1]):
            self.jobs = jobs
            with self.assertRaises(ValueError):
                self.review()

    def test_no_waiver_of_the_gate_itself(self):
        for status in ("success", "cancelled", "in_progress"):
            with self.assertRaises(ValueError):
                self.run_record["conclusion"] = status
                self.review()
        self.run_record["conclusion"] = "failure"
        with self.assertRaises(ValueError):
            self.review(log=gate().replace("abandoned", "failure"))
        with self.assertRaises(ValueError):
            self.review(log="")
        next(j for j in self.jobs if j["id"] == 102)["steps"][0]["name"] = "Set up job"
        with self.assertRaises(ValueError):
            self.review()

    def candidate_pr(self):
        latest = [j for j in self.jobs if j["run_attempt"] == 2]
        contexts = [dict(name=j["name"], status="COMPLETED", conclusion=j["conclusion"].upper(),
                         isRequired=j["name"] == policy.GATE,
                         detailsUrl=f'{capacity.WEB}/actions/runs/10/job/{j["id"]}') for j in latest]
        pr = dict(createdAt="2026-01-01T00:00:00Z", state="OPEN",
                  isDraft=False, isCrossRepository=False, baseRefName="main",
                  baseRefOid="base", headRefOid="a", headRefName="test", reviewDecision=None,
                  mergeable="MERGEABLE", mergeStateStatus="BLOCKED", reviewThreads=dict(totalCount=0, nodes=[]),
                  potentialMergeCommit=dict(tree=dict(oid="tree"), parents=dict(nodes=[dict(oid="base"), dict(oid="a")])),
                  commits=dict(nodes=[dict(commit=dict(statusCheckRollup=dict(
                      contexts=dict(totalCount=len(contexts), nodes=contexts))))]))
        return pr, contexts

    def test_head_base_tree_reviews_and_required_check(self):
        pr, contexts = self.candidate_pr()
        identity = dict(head="a", base="base", tree="tree")

        def check():
            capacity.validate_pr(pr, identity, self.run_record, self.jobs)

        check()
        for key, value in (("createdAt", "2026-01-02T00:00:00Z"), ("headRefOid", "new"),
                           ("baseRefOid", "new"), ("isDraft", True),
                           ("isCrossRepository", True), ("reviewDecision", "CHANGES_REQUESTED"),
                           ("reviewThreads", dict(totalCount=1, nodes=[dict(isResolved=False)])),
                           ("potentialMergeCommit", None), ("mergeable", "CONFLICTING")):
            with patch.dict(pr, {key: value}), self.assertRaises(ValueError):
                check()
        with patch.dict(identity, tree="different"), self.assertRaises(ValueError):
            check()
        contexts[0]["isRequired"] = True
        with self.assertRaises(ValueError):
            check()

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

    def test_a_copied_long_wait_is_not_a_second_attempt(self):
        for j in self.jobs:
            if j["conclusion"] == "cancelled":
                j.update(created_at="2026-01-01T00:00:00Z", started_at="2026-01-01T00:00:00Z",
                         completed_at="2026-01-01T00:31:00Z")
        with self.assertRaises(ValueError):
            self.review()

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

    def test_stale_result_or_incomplete_read_cannot_authorize(self):
        with patch("capacity.gh", return_value='[{"total_count":2,"jobs":[{}]}]'), self.assertRaises(ValueError):
            capacity.jobs_for(10)
        with patch.dict(os.environ, GITHUB_ACTIONS="true"), self.assertRaises(ValueError):
            capacity_local.candidate()

    def test_review_rechecks_evidence_and_pr_before_reporting(self):
        pr, _ = self.candidate_pr()
        identity = dict(head="a", tree="tree", base="base")
        runs = dict(total_count=1, workflow_runs=[self.run_record])
        with patch.multiple(capacity, candidate=lambda: identity, validate_rules=lambda: None,
                            jobs_for=lambda _: self.jobs, gate_log=lambda _: gate(), notes=annotation), \
                patch("capacity.api", side_effect=lambda p: runs if "workflows" in p else self.run_record), \
                patch("capacity.pull", return_value=pr) as pull, patch("capacity.git", return_value="") as git, \
                patch("capacity.verify", return_value={}) as verify, patch("builtins.print") as output:
            capacity.review(10)
            self.assertTrue(any("1800 秒" in str(x) for x in output.call_args_list))
            output.reset_mock()
            git.return_value = ".github/workflows/apple.yml"
            with self.assertRaises(ValueError):
                capacity.review(10)
            git.return_value = ""
            pull.side_effect = [pr, dict(pr, baseRefOid="other")]
            with self.assertRaises(ValueError):
                capacity.review(10)
            pull.side_effect = None
            verify.side_effect = [{}, {"changed": {}}]
            with self.assertRaises(ValueError):
                capacity.review(10)
            output.assert_not_called()

    def test_other_main_rules_or_broader_bypass_must_stop_review(self):
        check = dict(type="required_status_checks", parameters=dict(
            required_status_checks=[dict(context=policy.GATE, integration_id=15368)]))
        branch = [dict(check, ruleset_id=30714024)]
        rule = dict(id=30714024, enforcement="active", current_user_can_bypass="pull_requests_only",
                    conditions=dict(ref_name=dict(include=["refs/heads/main"], exclude=[])), rules=[check],
                    bypass_actors=[dict(actor_id=5, actor_type="RepositoryRole", bypass_mode="pull_request")])
        for item, rules, allowed in [(rule, branch, True), (rule, branch * 2, False),
                                     (rule, [], False), (dict(rule, bypass_actors=[]), branch, False),
                                     (dict(rule, current_user_can_bypass="always"), branch, False)]:
            with patch("capacity.api", side_effect=[item, rules]):
                if allowed:
                    capacity.validate_rules()
                else:
                    with self.assertRaises(ValueError):
                        capacity.validate_rules()
