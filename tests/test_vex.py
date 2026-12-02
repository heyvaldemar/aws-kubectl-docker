#!/usr/bin/env python3
"""Tests for scripts/make-vex.py, each failure planted.

    python3 -I tests/test_vex.py

A check that has never failed is a check nobody knows works, so every rule has
a case that breaks it: a finding nobody reviewed, a decision missing its
reason, a claim that stopped being true, a review of another source commit.
"""
import json
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


MAKE_VEX = os.path.join(ROOT, "scripts", "make-vex.py")
COMMIT = "a" * 40


def grype(*matches):
    return {"matches": [{
        "vulnerability": {"id": cve, "severity": sev, "fix": {"state": fix}},
        "artifact": {"name": pkg, "version": "1.0", "purl": f"pkg:deb/debian/{pkg}@1.0"},
    } for cve, sev, fix, pkg in matches]}


def facts(**files):
    return {"files": {path: {"needed": f.get("needed", []), "undefined": f.get("undefined", []),
                              "defined": [], "mentions": f.get("mentions", [])}
                      for path, f in files.items()}, "unparsed": []}


CLAIMS = {"claims": [
    {"id": "no-tls", "scope": "/app/", "needed_absent": ["libssl.so.3"], "mentions_absent": ["libssl"]},
    {"id": "no-glob", "scope": "/", "imports_absent": ["^glob$"]},
]}


class MakeVex(unittest.TestCase):
    def run_vex(self, decisions, findings, image_facts=None, claims=CLAIMS, source_commit=COMMIT, extra=()):
        with tempfile.TemporaryDirectory() as tmp:
            def put(name, doc):
                path = os.path.join(tmp, name)
                with open(path, "w") as fh:
                    json.dump(doc, fh)
                return path
            scan = "pkg:oci/x?arch=amd64|" + put("grype.json", findings)
            if image_facts is not None:
                scan += "," + put("facts.json", image_facts)
            out = os.path.join(tmp, "vex.json")
            cmd = [sys.executable, "-I", MAKE_VEX, "--decisions", put("decisions.json", {"decisions": decisions}),
                   "--claims", put("claims.json", claims), "--source-commit", source_commit,
                   "--id", "https://example.test/vex", "--timestamp", "2026-12-01T00:00:00Z",
                   "--product", "pkg:oci/x@sha256%3Aindex", "--scan", scan, "--out", out, *extra]
            r = subprocess.run(cmd, capture_output=True, text=True)
            doc = json.load(open(out, encoding="utf-8")) if os.path.exists(out) else None
            return r, doc

    def decision(self, **kw):
        d = {"vulnerability": "CVE-1", "status": "not_affected", "justification": "vulnerable_code_not_in_execute_path",
             "impact_statement": "not called", "reviewed": "2026-12-01", "evidence": "read the code"}
        d.update(kw)
        return d

    def test_an_unreviewed_finding_is_under_investigation(self):
        r, doc = self.run_vex([], grype(("CVE-1", "Low", "not-fixed", "libc6")))
        self.assertEqual(r.returncode, 0)
        self.assertEqual(doc["statements"][0]["status"], "under_investigation")

    def test_a_decision_gives_its_status_and_reason(self):
        r, doc = self.run_vex([self.decision()], grype(("CVE-1", "High", "wont-fix", "libc6")))
        st = doc["statements"][0]
        self.assertEqual((r.returncode, st["status"], st["justification"]), (0, "not_affected", "vulnerable_code_not_in_execute_path"))

    def test_a_high_finding_with_a_fix_and_no_decision_blocks(self):
        r, _ = self.run_vex([], grype(("CVE-1", "High", "fixed", "libc6")))
        self.assertEqual(r.returncode, 1)
        self.assertIn("BLOCKED", r.stdout)

    def test_warn_only_reports_an_unreviewed_high_finding_and_does_not_stop(self):
        r, doc = self.run_vex([], grype(("CVE-1", "High", "fixed", "libc6")), extra=["--warn-only"])
        self.assertEqual(r.returncode, 0)
        self.assertIn("WARNING (does not stop the release): CVE-1", r.stdout)
        self.assertEqual(doc["statements"][0]["status"], "under_investigation")

    def test_warn_only_never_lets_a_claim_that_stopped_holding_through(self):
        d = self.decision(vulnerability="*", package="libssl3t64", claim="no-tls")
        f = facts(**{"/app/llama-server": {"needed": ["libssl.so.3"]}})
        r, _ = self.run_vex([d], grype(("CVE-9", "High", "wont-fix", "libssl3t64")), f, extra=["--warn-only"])
        self.assertEqual(r.returncode, 1)

    def test_a_high_finding_with_a_fix_and_a_decision_does_not_block(self):
        r, _ = self.run_vex([self.decision()], grype(("CVE-1", "High", "fixed", "libc6")))
        self.assertEqual(r.returncode, 0)

    def test_a_decision_without_its_evidence_is_refused(self):
        d = self.decision()
        del d["evidence"]
        r, _ = self.run_vex([d], grype(("CVE-1", "Low", "fixed", "libc6")))
        self.assertEqual(r.returncode, 2)

    def test_not_affected_needs_a_justification_from_the_list(self):
        r, _ = self.run_vex([self.decision(justification="because")], grype(("CVE-1", "Low", "fixed", "libc6")))
        self.assertEqual(r.returncode, 2)

    def test_affected_needs_an_action(self):
        r, _ = self.run_vex([self.decision(status="affected")], grype(("CVE-1", "Low", "fixed", "libc6")))
        self.assertEqual(r.returncode, 2)

    def test_a_decision_for_every_cve_needs_a_claim(self):
        r, _ = self.run_vex([self.decision(vulnerability="*", package="libssl3t64")], grype(("CVE-1", "Low", "fixed", "libssl3t64")))
        self.assertEqual(r.returncode, 2)

    def test_a_package_decision_applies_only_to_that_package(self):
        d = self.decision(package="libssl3t64")
        r, doc = self.run_vex([d], grype(("CVE-1", "Low", "not-fixed", "libc6")))
        self.assertEqual(doc["statements"][0]["status"], "under_investigation")

    def test_a_claim_that_holds_lets_the_decision_stand(self):
        d = self.decision(vulnerability="*", package="libssl3t64", claim="no-tls")
        f = facts(**{"/app/llama-server": {"needed": ["libc.so.6"]}})
        r, doc = self.run_vex([d], grype(("CVE-9", "High", "wont-fix", "libssl3t64")), f)
        self.assertEqual((r.returncode, doc["statements"][0]["status"]), (0, "not_affected"))

    def test_a_claim_that_stopped_holding_stops_the_document(self):
        d = self.decision(vulnerability="*", package="libssl3t64", claim="no-tls")
        f = facts(**{"/app/llama-server": {"needed": ["libssl.so.3"]}})
        r, _ = self.run_vex([d], grype(("CVE-9", "High", "wont-fix", "libssl3t64")), f)
        self.assertEqual(r.returncode, 1)
        self.assertIn("claim `no-tls` does not hold", r.stdout)

    def test_a_claim_over_an_import_is_checked_too(self):
        d = self.decision(claim="no-glob")
        f = facts(**{"/usr/lib/libx.so": {"undefined": ["glob"]}})
        r, _ = self.run_vex([d], grype(("CVE-1", "Low", "fixed", "libc6")), f)
        self.assertEqual(r.returncode, 1)

    def test_a_claim_with_nothing_to_check_does_not_hold(self):
        d = self.decision(claim="no-tls")
        r, _ = self.run_vex([d], grype(("CVE-1", "Low", "fixed", "libc6")), facts(**{"/usr/lib/other.so": {}}))
        self.assertEqual(r.returncode, 1)

    def test_a_claim_without_the_facts_to_check_it_is_refused(self):
        d = self.decision(claim="no-tls")
        r, _ = self.run_vex([d], grype(("CVE-1", "Low", "fixed", "libc6")), None)
        self.assertEqual(r.returncode, 2)

    def test_a_decision_naming_a_claim_nobody_defined_is_refused(self):
        d = self.decision(claim="made-up")
        r, _ = self.run_vex([d], grype(("CVE-1", "Low", "fixed", "libc6")), facts(**{"/app/x": {}}))
        self.assertEqual(r.returncode, 2)

    def test_a_source_review_of_another_commit_stops_the_document(self):
        d = self.decision(source_commit="b" * 40)
        r, _ = self.run_vex([d], grype(("CVE-1", "Low", "fixed", "libc6")))
        self.assertEqual(r.returncode, 1)
        self.assertIn("review it again", r.stdout)

    def test_a_source_review_of_this_commit_stands(self):
        d = self.decision(source_commit=COMMIT)
        r, doc = self.run_vex([d], grype(("CVE-1", "Low", "fixed", "libc6")))
        self.assertEqual((r.returncode, doc["statements"][0]["status"]), (0, "not_affected"))

    def test_a_decision_matching_nothing_is_reported(self):
        r, _ = self.run_vex([self.decision(vulnerability="CVE-404")], grype(("CVE-1", "Low", "fixed", "libc6")))
        self.assertIn("matches no finding", r.stdout)

    def test_every_statement_names_the_index_and_the_image(self):
        r, doc = self.run_vex([], grype(("CVE-1", "Low", "not-fixed", "libc6")))
        ids = [p["@id"] for p in doc["statements"][0]["products"]]
        self.assertEqual(ids, ["pkg:oci/x@sha256%3Aindex", "pkg:oci/x?arch=amd64"])

    def test_the_index_names_the_packages_of_every_image(self):
        r, doc = self.run_vex([], grype(("CVE-1", "Low", "not-fixed", "libc6")))
        subs = {p["@id"]: [s["@id"] for s in p.get("subcomponents", [])] for p in doc["statements"][0]["products"]}
        self.assertEqual(subs["pkg:oci/x@sha256%3Aindex"], ["pkg:deb/debian/libc6@1.0"])
        self.assertEqual(subs["pkg:oci/x?arch=amd64"], ["pkg:deb/debian/libc6@1.0"])

    def test_a_report_that_is_not_grype_output_is_refused(self):
        r, _ = self.run_vex([], {"nothing": []})
        self.assertEqual(r.returncode, 2)


if __name__ == "__main__":
    unittest.main(verbosity=1)
