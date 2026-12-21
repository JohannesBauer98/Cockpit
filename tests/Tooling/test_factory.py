"""Exercise the development lifecycle with real Git revisions and isolated service doubles."""
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

from tools import factory


class DevelopmentWorkflowTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.issue = {"number": 7, "state": "open", "title": "Show quote age", "body": "See stale quotes.",
                      "labels": [{"name": "status:ready"}, {"name": "run:runner"}]}
        self.repo = self.root / "upstream"
        self.repo.mkdir()
        factory.git(self.repo, "init", "-q")
        factory.git(self.repo, "config", "user.name", "Factory test")
        factory.git(self.repo, "config", "user.email", "test@example.invalid")
        factory.git(self.repo, "commit", "-q", "--allow-empty", "-m", "base")
        self.base = factory.git(self.repo, "rev-parse", "HEAD")
        self.output = self.root / "output"
        self.event = self.root / "event"
        for mock in (patch.object(factory, "GIT_URL", str(self.repo)), patch.dict(os.environ, {
            "GITHUB_EVENT_PATH": str(self.event), "GITHUB_EVENT_NAME": "issue_comment",
            "GITHUB_OUTPUT": str(self.output), "FACTORY_RUNNER_ENABLED": "true", "SUITE": "macos"})):
            mock.start()
            self.addCleanup(mock.stop)
        self.comments = []
        self.pr = None
        self.reviews = []
        self.statuses = []

    def api(self, path, method="GET", data=None):
        if path == "issues/7":
            return self.issue
        if path == "issues/7/labels" and method == "POST":
            self.issue["labels"].extend({"name": name} for name in data["labels"])
            return self.issue["labels"]
        if path.startswith("issues/7/labels/") and method == "DELETE":
            label = path.split("/")[-1].replace("%3A", ":")
            self.issue["labels"] = [item for item in self.issue["labels"] if item["name"] != label]
            return None
        if path.startswith("issues/7/comments?"):
            return self.comments
        if path == "issues/7/comments" and method == "POST":
            comment = {**data, "id": 10 + len(self.comments), "created_at": "t1", "updated_at": "t1",
                       "user": {"login": "github-actions[bot]", "type": "Bot"}}
            self.comments.append(comment)
            return comment
        if path.startswith("pulls?"):
            return [self.pr] if self.pr else []
        if path == "pulls" and method == "POST":
            self.pr = dict(data, number=12, state="open", merged=False, html_url="PR-12",
                           base={"ref": "main", "repo": {"full_name": factory.REPOSITORY}, "sha": self.base},
                           head={"repo": {"full_name": factory.REPOSITORY}, "sha": self.head, "ref": data["head"]})
            return self.pr
        if path == "pulls/12":
            return self.pr
        if path == "pulls/12/reviews" and method == "POST":
            self.reviews.append(data)
            return {}
        if path.startswith("statuses/") and method == "POST":
            self.assertEqual(path, f"statuses/{self.head}")
            self.statuses.append((path, data))
            return {}
        self.fail(f"Unexpected API call {method} {path}")

    def test_workflow_issue_reads_require_authentication(self):
        with patch.dict(os.environ, {"GITHUB_ACTIONS": "true", "GH_TOKEN": ""}), patch.object(factory, "urlopen") as send:
            with self.assertRaisesRegex(RuntimeError, "GH_TOKEN"):
                factory.open_issue(7)
            send.assert_not_called()

            os.environ["GH_TOKEN"] = "test-token"
            send.return_value.__enter__.return_value.read.return_value = json.dumps(self.issue).encode()
            self.assertEqual(factory.open_issue(7), self.issue)
            request = send.call_args.args[0]
            self.assertEqual(request.get_header("Authorization"), "Bearer test-token")

    def test_issue_workflow_requires_owner_before_planning(self):
        workflow = (Path(__file__).parents[2] / ".github/workflows/cockpit-issues.yml").read_text()
        owner_gate = """      github.repository_id == '1448094784' && github.ref == 'refs/heads/main' &&
      github.actor_id == '72865412' && github.triggering_actor == 'JohannesBauer98' &&
      !github.event.issue.pull_request &&
      ((github.event_name == 'issues' && github.event.action == 'opened'"""
        self.assertIn(owner_gate, workflow)
        self.assertIn("  define:\n    name: Refine issue\n    needs: plan\n    if: needs.plan.outputs.operation == 'define'",
                      workflow)

    def directory(self, name):
        path = self.root / name
        path.mkdir()
        return path

    def plan(self, comment, *, pr=False):
        self.event.write_text(json.dumps({"issue": {"number": 12, "pull_request": {}} if pr else {"number": 7},
                                          "comment": {"body": comment, "id": 20}}))
        self.output.write_text("")
        factory.plan(self.repo)
        return json.loads(self.output.read_text().splitlines()[0].removeprefix("plan="))

    def label_plan(self, label):
        self.event.write_text(json.dumps({"issue": self.issue, "label": {"name": label}}))
        self.output.write_text("")
        with patch.dict(os.environ, GITHUB_EVENT_NAME="issues"):
            factory.plan(self.repo)
        return self.output.read_text()

    def definition(self):
        plan = self.plan("/define")
        definition = {"specification": "Show age", "acceptance_criteria": "A date appears",
                      "comparison": "Same synthetic quote", "macos_scenes": "", "iphone_scenes": "",
                      "changes": "Include the quote age."}
        result = self.directory("definition")
        with patch.object(factory, "ask_codex", return_value=definition):
            factory.define(plan, result, self.root)
        with patch.dict(self.issue, labels=[{"name": factory.TO_REFINE}]):
            factory.finish_refinement(plan, result)
        body = self.comments[-1]["body"]
        return "/run " + factory.digest(factory.definition_text(body))

    def mirror_opening(self):
        owner = {"id": 72865412, "login": "JohannesBauer98"}
        body = ("Tracked in [Cockpit Software Factory · JOHA-2](https://multica.ai/johannes-bauer/issues/JOHA-2). "
                "High priority. Multica owns delivery and review for this issue.\n\n## Idea or problem")
        return {"action": "opened", "repository": {"full_name": "JohannesBauer98/Cockpit", "owner": owner},
                "sender": owner, "issue": dict(self.issue, number=235, user=owner.copy(), body=body, labels=[])}

    def test_owner_mirror_opening_stops_before_issue_lookup(self):
        event = self.mirror_opening()
        body = event["issue"]["body"]
        for text in (body, body.split(" High priority")[0].replace("JOHA-2", "JOHA-101")):
            with self.subTest(body=text), patch.dict(os.environ, GITHUB_EVENT_NAME="issues"), \
                    patch.object(factory, "api") as api:
                event["issue"]["body"] = text
                self.event.write_text(json.dumps(event))
                self.output.write_text("")
                factory.plan(self.repo)
                api.assert_not_called()
                self.assertEqual(self.output.read_text(), "")

    def test_only_exact_owner_mirrors_skip_automatic_refinement(self):
        event = self.mirror_opening()
        issue = event["issue"]
        repository = event["repository"]
        body = issue["body"]
        contributor = {"login": "contributor", "id": 123}
        ordinary = [
            dict(issue, user=contributor), dict(issue, user=contributor, body="Ordinary issue"),
            dict(issue, user=None), dict(issue, user={}), dict(issue, user=dict(issue["user"], id=123)),
            dict(issue, user=dict(issue["user"], login="contributor")),
            {key: value for key, value in issue.items() if key != "user"},
            {key: value for key, value in issue.items() if key != "body"},
        ]
        for text in [None, "", "Ordinary issue", " " + body, "See also\n" + body,
                     body.replace("multica.ai", "multica.ai.example"), body.replace("https:", "http:"),
                     body.replace("johannes-bauer", "other"), body.replace("Cockpit Software Factory", "Other"),
                     body.replace("JOHA-2", "JOHA-3", 1), body.replace(").", ")"), body.replace(").", ").extra"),
                     *(body.replace("JOHA-2", key) for key in ("JOHA-0", "JOHA-01", "JOHA--1", "JOHA-2a", "JOHA-٢"))]:
            ordinary.append(dict(issue, body=text))
        for candidate in ordinary:
            with self.subTest(issue=candidate):
                self.assertEqual(factory.request("issues", dict(event, issue=candidate)), ("define", "235", "", ""))
        for repo in [None, {}, dict(repository, owner=None), dict(repository, full_name="JohannesBauer98/Other")]:
            with self.subTest(repository=repo):
                self.assertEqual(factory.request("issues", dict(event, repository=repo))[0], "define")

    def test_mirror_link_does_not_override_explicit_controls(self):
        event = self.mirror_opening()
        for label, action in [(factory.TO_REFINE, "define"), (factory.READY, "approve")]:
            labeled = dict(event, action="labeled", label={"name": label})
            self.assertEqual(factory.request("issues", labeled)[0], action)
        for command, action in [("/define", "define"), ("/run", "implement")]:
            comment = dict(event, action="created", comment={"body": command})
            self.assertEqual(factory.request("issue_comment", comment)[0], action)
        dispatch = dict(event, inputs={"operation": "define", "number": "235"})
        self.assertEqual(factory.request("workflow_dispatch", dispatch)[0], "define")

    def test_opening_an_issue_starts_refinement_once_and_waits_for_approval(self):
        self.issue["labels"] = [{"name": "bug"}]
        self.event.write_text(json.dumps({"action": "opened", "issue": self.issue}))
        with patch.dict(os.environ, GITHUB_EVENT_NAME="issues", FACTORY_RUNNER_ENABLED="false"), \
                patch.object(factory, "api", side_effect=self.api):
            factory.plan(self.repo)
            selection = json.loads(self.output.read_text().splitlines()[0].removeprefix("plan="))
            self.assertEqual(selection["operation"], "define")
            factory.begin_refinement(selection)
            self.assertEqual(factory.issue_labels(self.issue), {factory.TO_REFINE, "bug"})
            result = self.directory("definition")
            (result / "definition.md").write_text("<!-- cockpit-definition example -->\nShow quote age")
            factory.finish_refinement(selection, result)
            self.output.write_text("")
            factory.begin_refinement(selection)
            self.assertEqual(self.output.read_text(), "")
            self.assertEqual(factory.issue_labels(self.issue), {factory.NEEDS_APPROVAL, "bug"})

    def test_labels_start_definition_and_allow_either_order_for_runner_approval(self):
        with patch.object(factory, "api", side_effect=self.api), patch.object(factory, "optional_ref", return_value=None):
            self.definition()
            self.assertIn("operation=define", self.label_plan(factory.TO_REFINE))
            self.assertEqual(self.label_plan(factory.NEEDS_APPROVAL), "")
            self.issue["labels"] = [{"name": factory.READY}, {"name": factory.NEEDS_APPROVAL}, {"name": "run:runner"}]
            self.assertIn("operation=approve", self.label_plan(factory.READY))
            factory.approve_and_plan(self.repo, {"number": 7, "language": "en", "during_refinement": False})
            self.assertIn("implementation=", self.output.read_text())
            self.assertEqual(factory.issue_labels(self.issue), {factory.READY, "run:runner"})
            self.assertIn("operation=implement", self.label_plan("run:runner"))
            self.issue["labels"] = [{"name": factory.IN_REVIEW}, {"name": "run:runner"}]
            self.assertEqual(self.label_plan("run:runner"), "")

    def test_approval_is_bound_to_issue_content_author_and_route(self):
        with patch.object(factory, "api", side_effect=self.api), patch.object(factory, "optional_ref", return_value=None):
            command = self.definition()
            self.assertEqual(self.plan(command)["operation"], "implement")
            for labels in (["run:runner"], ["status:ready", "run:local"],
                           ["status:ready", "run:runner", "run:local"]):
                with self.subTest(labels=labels), patch.dict(self.issue, labels=[{"name": name} for name in labels]):
                    with self.assertRaises(ValueError):
                        self.plan(command)
            with patch.dict(self.issue, body="Changed after approval"), self.assertRaises(ValueError):
                self.plan(command)
            self.comments[0]["user"]["login"] = "contributor"
            with self.assertRaises(ValueError):
                self.plan(command)

    def test_run_approves_the_latest_unedited_definition_before_the_command(self):
        with patch.object(factory, "api", side_effect=self.api), patch.object(factory, "optional_ref", return_value=None):
            explicit = self.definition()
            comment = self.comments[0]
            self.assertEqual(self.plan("/run"), self.plan(explicit))
            self.comments.append({**comment, "id": 21})
            with self.assertRaisesRegex(ValueError, "No matching definition"):
                self.plan("/run")
            self.comments.pop()
            comment["updated_at"] = "t2"
            with self.assertRaisesRegex(ValueError, "No matching definition"):
                self.plan("/run")

    def test_refinement_label_revokes_approval_and_plain_comments_require_refinement(self):
        labels = [{"name": factory.READY}, {"name": "bug"}, {"name": "run:runner"}]
        self.issue["labels"] = labels
        event = {"issue": self.issue, "comment": {"body": "Cover missing quotes."}}
        self.assertEqual(factory.request("issue_comment", event)[0], "skip")
        with patch.object(factory, "api", side_effect=self.api):
            self.issue["labels"].append({"name": factory.TO_REFINE})
            self.assertEqual(factory.request("issues", {"issue": self.issue, "label": {"name": factory.TO_REFINE}})[0],
                             "define")
            plan = {"number": 7, "revision": factory.issue_revision(self.issue), "label_request": True,
                    "automatic": False}
            factory.begin_refinement(plan)
            self.assertEqual(factory.issue_labels(self.issue), {factory.TO_REFINE, "bug", "run:runner"})
            self.assertEqual(factory.request("issue_comment", event)[0], "define")
            with self.assertRaises(ValueError):
                factory.runner_issue(7)

    def test_publishing_a_revised_definition_requires_fresh_approval(self):
        response = {"specification": "Show quote age and source", "acceptance_criteria": "Both appear",
                    "comparison": "Same quote", "macos_scenes": "overview", "iphone_scenes": "",
                    "changes": "Include the quote source."}
        with patch.object(factory, "api", side_effect=self.api), patch.object(factory, "optional_ref", return_value=None):
            old_command = self.definition()
            self.comments.append({"id": 11, "body": "Please include the quote source.",
                                  "user": {"login": "contributor", "type": "User"}})
            refinement = self.plan("/define Show the quote source as well")
            factory.begin_refinement(refinement)
            result = self.directory("revision")
            with patch.object(factory, "ask_codex", return_value=response) as agent:
                factory.define(refinement, result, self.root)
                self.assertIn("Please include the quote source.", agent.call_args.args[1])
                self.assertNotIn("preview_edits", agent.call_args.kwargs["fields"])
            preview = json.loads((result / "preview.json").read_text())
            self.assertEqual(preview, {"scenes": {"macos": "overview"}, "language": "en"})
            with patch.object(factory, "publish_images", return_value="https://example.test/commit") as publish:
                factory.finish_refinement(refinement, result)
                publish.assert_called_once_with(7, refinement["revision"], result / "images",
                                                ["macos.png"], collection="issues")
            proposal = factory.definition_text(self.comments[-1]["body"])
            self.assertIn("![Current macOS interface](https://example.test/commit/macos.png)", proposal)
            self.assertNotIn("Current UI reference for iPhone", proposal)
            self.assertEqual(factory.issue_labels(self.issue), {factory.NEEDS_APPROVAL, "run:runner"})
            self.issue["labels"].append({"name": factory.READY})
            factory.approve_definition({"number": 7, "during_refinement": False})
            self.assertEqual(factory.issue_labels(self.issue), {factory.READY, "run:runner"})
            with self.assertRaisesRegex(ValueError, "No matching definition"):
                self.plan(old_command)
            self.assertEqual(self.plan("/run")["operation"], "implement")

    def test_native_references_capture_each_platform_from_unmodified_source(self):
        view = self.repo / "src/Shared/QuoteView.swift"
        view.parent.mkdir(parents=True)
        view.write_text('Text("Quote")')
        preview = {"scenes": {"macos": "quote", "iphone": "phone-quote"}, "language": "de"}
        folder = self.directory("preview")
        (folder / "preview.json").write_text(json.dumps(preview))

        def capture(source, platform, scenes, language, directory):
            self.assertEqual(source, self.repo.resolve())
            self.assertEqual(view.read_text(), 'Text("Quote")')
            self.assertEqual(language, "de")
            self.assertEqual(scenes, [preview["scenes"][platform]])
            directory.mkdir()
            image = directory / "scene.png"
            image.write_bytes(platform.encode())
            return {scenes[0]: image}

        with patch.object(factory, "capture", side_effect=capture):
            factory.render_previews(self.repo, folder)
        self.assertEqual(view.read_text(), 'Text("Quote")')
        for platform in preview["scenes"]:
            self.assertEqual((folder / "images" / f"{platform}.png").read_bytes(), platform.encode())

    def test_native_references_reject_source_edits(self):
        view = self.repo / "src/Shared/QuoteView.swift"
        view.parent.mkdir(parents=True)
        view.write_text('Text("Quote")')
        folder = self.directory("unsafe-preview")
        (folder / "preview.json").write_text(json.dumps({
            "scenes": {"macos": "quote"},
            "language": "en",
            "edits": [{"path": "src/Shared/QuoteView.swift", "before": 'Text("Quote")',
                       "after": 'Text("Untrusted issue content")'}],
        }))

        with patch.object(factory, "capture") as capture, \
                self.assertRaisesRegex(ValueError, "only a native scene selection"):
            factory.render_previews(self.repo, folder)
        capture.assert_not_called()
        self.assertEqual(view.read_text(), 'Text("Quote")')

    def test_linked_pr_marks_review_and_only_a_merge_marks_implemented(self):
        self.pr = {"body": "Closes #7", "state": "open", "merged": False,
                   "base": {"ref": "main", "repo": {"full_name": factory.REPOSITORY}},
                   "head": {"repo": {"full_name": factory.REPOSITORY}}}
        with patch.object(factory, "api", side_effect=self.api):
            factory.sync_pr_issues(self.pr)
            self.assertEqual(factory.issue_labels(self.issue), {factory.IN_REVIEW, "run:runner"})
            self.pr["state"] = "closed"
            factory.sync_pr_issues(self.pr)
            self.assertNotIn(factory.IMPLEMENTED, factory.issue_labels(self.issue))
            self.pr["merged"] = True
            self.issue["state"] = "closed"
            factory.sync_pr_issues(self.pr)
            self.assertEqual(factory.issue_labels(self.issue), {factory.IMPLEMENTED, "run:runner"})

    def test_merge_push_syncs_linked_issue_once(self):
        self.head = self.base
        pr = self.api("pulls", "POST", {"head": "feature", "body": "Closes #7"})
        with patch.object(factory, "api", side_effect=self.api):
            factory.sync_status_event({"number": 12, "pull_request": {}})
        self.assertIn(factory.IN_REVIEW, factory.issue_labels(self.issue))
        pr.update(state="closed", merged=True, merge_commit_sha=self.head)
        def merged_api(path, *args):
            if path.startswith("commits/"):
                return [pr]
            return self.api(path, *args)
        with patch.object(factory, "api", side_effect=merged_api):
            factory.sync_status_event({"commits": [{"id": "a" * 40}, {"id": self.head}]})
        self.assertEqual(factory.issue_labels(self.issue), {factory.IMPLEMENTED, "run:runner"})

    def test_issue_to_draft_to_both_platforms_and_review(self):
        def implement(source, prompt, workspace, **options):
            self.assertIn("A date appears", prompt)
            for relative in ("src/Shared/Quote.swift", "tests/Tooling/test_quote.py"):
                path = source / relative
                path.parent.mkdir(parents=True)
                path.write_text("approved change")
            return {"change": "Show quote age on Mac and iPhone.",
                    "before": "A saved quote had no date.", "after": "The same quote shows its date."}

        with patch.object(factory, "api", side_effect=self.api), patch.object(factory, "optional_ref", return_value=None):
            plan = self.plan(self.definition())
            result = self.directory("implementation")
            with patch.object(factory, "ask_codex", side_effect=implement):
                factory.implement(plan, result, self.directory("implementation-work"))
            change = json.loads((result / "manifest.json").read_text())
            self.head = change["head"]
            factory.publish_implementation(plan, result, change, self.directory("publisher"))
            for value in ("Closes #7", "Show quote age on Mac and iPhone.", "A saved quote had no date.",
                          "The same quote shows its date.", "## Verification", "Checks have not been run", self.head):
                self.assertIn(value, self.pr["body"])
            published = json.loads(self.output.read_text().split("published_pr=")[-1])
            self.assertEqual(published, {"number": 12, "head": self.head})
            with patch.dict(os.environ, FACTORY_PLAN=json.dumps(published)), patch.object(
                    sys, "argv", ["factory.py", "mark-review", "."]):
                factory.main()
            self.assertIn(factory.IN_REVIEW, factory.issue_labels(self.issue))
            review = self.plan("/cockpit-review " + self.head, pr=True)
            self.assertNotEqual(review["head"], review["base"])
            run_id = "synthetic-review-run"
            with patch.dict(os.environ, FACTORY_PLAN=json.dumps(review), GITHUB_RUN_ID=run_id), patch.object(
                    sys, "argv", ["factory.py", "prepare-candidate", "."]):
                factory.main()
            review = json.loads(self.output.read_text().split("review=")[-1].splitlines()[0])
            self.assertEqual(review["suites"], ["macos", "iphone", "tooling"])
            reports = self.directory("reports")
            commands = []

            def execute(command, cwd):
                commands.append(command)
                if "test-phone.py" in " ".join(command):
                    return False, ["Simulator failed"]
                return True, []

            for suite in review["suites"]:
                with patch.dict(os.environ, SUITE=suite), patch.object(factory, "run_platform_check", side_effect=execute):
                    if suite == "iphone":
                        with self.assertRaisesRegex(ValueError, "iphone verification failed"):
                            factory.verify(review, reports, self.directory(suite))
                    else:
                        factory.verify(review, reports, self.directory(suite))
            self.assertEqual(commands, [command for suite in review["suites"]
                                        for command in factory.suite_checks(suite).values()])
            assessment = {"before": "No date", "after": "Date shown", "findings": "Simulator failed", "verdict": "pass"}
            with patch.object(factory, "ask_codex", return_value=assessment):
                factory.inspect_review(review, reports, self.directory("reviewer"))
            manifest = json.loads((reports / "manifest.json").read_text())
            with patch.dict(os.environ, GITHUB_RUN_ID=run_id):
                factory.publish_verification(review, reports, manifest)
            self.assertIn("result=failure", self.output.read_text())
            self.assertEqual(self.statuses, [(f"statuses/{self.head}", {
                "context": "Cockpit development / review", "state": state,
                "target_url": f"https://github.com/{factory.REPOSITORY}/actions/runs/{run_id}"})
                for state in ("pending", "failure")])
            posted = self.reviews[0]
            self.assertEqual(posted["commit_id"], self.head)
            for value in ("No date", "Date shown", "Simulator failed", "iPhone simulator UI tests · Failed",
                          "Tooling tests · Passed"):
                self.assertIn(value, posted["body"])
            self.pr["head"]["sha"] = self.base
            with self.assertRaisesRegex(ValueError, "current PR head"):
                factory.publish_verification(review, reports, manifest)
            self.assertEqual(len(self.reviews), 1)

    def test_new_phone_test_is_selected_by_its_diff_then_by_its_workflow(self):
        planner = factory.affected
        def write(path, source):
            target = self.repo / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(source)

        def commit():
            factory.git(self.repo, "add", ".")
            factory.git(self.repo, "commit", "-qm", "candidate edit")
            return factory.git(self.repo, "rev-parse", "HEAD")

        def select(base):
            paths = planner.changed_paths(base, cwd=self.repo)
            return planner.candidate_phone_tests(paths, base, self.repo)

        suite = """final class CockpitPhoneUITests: XCTestCase {
  func testGermanPrivacy() {
    tap("phone.privacy")
  }
  func testBaseCurrencySavesAndPersistsAfterRelaunch() {
    tap("phone.currency")
  }
}
"""
        view = """struct Shell {
  private var arbitraryName: some View {
    button.accessibilityIdentifier("phone.privacy")
  }
}
"""
        root = 'src/iOS/CockpitPhoneUI/AppShell/PhoneRootView.swift'
        settings = 'src/iOS/CockpitPhoneUI/Features/Settings/PhoneSettings.swift'
        write(root, view)
        write(settings, '// Settings')
        write(planner.PHONE_SUITE, suite)
        base = commit()
        new_file = planner.PHONE_TEST_DIR + 'NewTests.swift'
        new_tests = """final class NewTests: XCTestCase {
  func testBrandNew() {
    openControls()
  }
  private func openControls() {
    tapPrivacy()
  }
  private func tapPrivacy() {
    tap("phone.privacy")
  }
}
"""
        write(new_file, new_tests)
        with_test = commit()
        self.assertEqual(select(base), ["testBrandNew"])

        write(new_file, new_tests.replace('tap("phone.privacy")', 'assertVisible("phone.privacy")'))
        with_helper = commit()
        self.assertEqual(select(with_test), ["testBrandNew"])

        write(root, view.replace("button.", "button.bold()."))
        with_view = commit()
        self.assertEqual(select(with_helper), ["testBrandNew", "testGermanPrivacy"])

        write(settings, '// Updated settings')
        commit()
        self.assertEqual(select(with_view), ["testBaseCurrencySavesAndPersistsAfterRelaunch"])
        self.assertEqual(select(with_helper), ["testBaseCurrencySavesAndPersistsAfterRelaunch",
                                               "testBrandNew", "testGermanPrivacy"])

        # A new test with no stable identifier stays eligible on app edits.
        write(new_file, new_tests.replace('testBrandNew', 'testWithoutIdentifiers')
              .replace('tap("phone.privacy")', 'assertVisible("Hide amounts")'))
        without_identifiers = commit()
        write(settings, '// Another settings change')
        commit()
        self.assertIn("testWithoutIdentifiers", select(without_identifiers))
        self.assertIsNone(planner.candidate_phone_tests(
            [settings, "src/Shared/UnknownArea.swift"], without_identifiers, self.repo))

    def test_iphone_diff_and_missing_report_retry_only_the_selected_scope(self):
        with patch.object(factory, "api", side_effect=self.api):
            suite = self.repo / factory.affected.PHONE_SUITE
            suite.parent.mkdir(parents=True)
            suite.write_text((factory.affected.ROOT / factory.affected.PHONE_SUITE).read_text())
            factory.git(self.repo, "add", ".")
            factory.git(self.repo, "commit", "-qm", "existing test suite")
            self.base = factory.git(self.repo, "rev-parse", "HEAD")
            definition = self.definition()
            approval = definition.split()[-1]
            path = self.repo / "src/iOS/CockpitPhoneUI/Features/Settings/PhoneSettings.swift"
            path.parent.mkdir(parents=True)
            path.write_text("// Settings")
            factory.git(self.repo, "add", ".")
            factory.git(self.repo, "commit", "-qm", "iPhone-only change")
            self.head = factory.git(self.repo, "rev-parse", "HEAD")
            factory.api("pulls", "POST", {"head": "codex/factory/issue-7", "draft": True, "body": "Closes #7"})
            plan = {"operation": "review", "number": 12, "issue": 7, "approval": approval, "head": self.head,
                    "base": self.base, "factory": True, "scenes": {"macos": [], "iphone": []}}
            self.output.write_text("")
            with patch.dict(os.environ, GITHUB_RUN_ID="synthetic-review-run", GITHUB_EVENT_NAME="repository_dispatch"):
                factory.prepare_candidate(plan, self.directory("scope"))
            plan = json.loads(self.output.read_text().splitlines()[0].removeprefix("review="))
            self.assertEqual(plan["suites"], ["iphone"])
            selected = plan["iphone_tests"]
            self.assertIn("testBaseCurrencySavesAndPersistsAfterRelaunch", selected)
            self.assertEqual(json.loads(factory.suite_checks("iphone", selected)["iPhone simulator UI tests"][-1]),
                             selected)
            reports = self.directory("missing")
            with patch.object(factory, "ask_codex", side_effect=ValueError("Reviewer unavailable")):
                factory.inspect_review(plan, reports, self.directory("reviewer"))
            manifest = json.loads((reports / "manifest.json").read_text())
            self.assertEqual(manifest["outcomes"], dict.fromkeys(factory.suite_checks("iphone")))
            with patch.dict(os.environ, FACTORY_ALLOW_RETRY="true"):
                self.assertEqual(factory.verification_retry(plan, manifest), ("verify", plan))
                factory.publish_verification(plan, reports, manifest)
                self.assertIn("iPhone simulator UI tests · No check result reported", self.reviews[0]["body"])
                self.assertIn(selected[0], self.reviews[0]["body"])
                self.assertNotIn("macOS build", self.reviews[0]["body"])

    def test_failed_checks_prepare_one_repair_of_the_exact_factory_draft(self):
        with patch.object(factory, "api", side_effect=self.api):
            approval = self.definition().split()[-1]
            self.issue["labels"] = [{"name": factory.IN_REVIEW}, {"name": "run:runner"}]
            self.head = self.base
            branch = "codex/factory/issue-7"
            factory.api("pulls", "POST", {"head": branch, "draft": True,
                                         "body": f"<!-- cockpit-issue 7 {approval} -->\nCloses #7"})
            plan = {"number": 12, "issue": 7, "approval": approval, "head": self.head, "base": self.base,
                    "factory": True, "suites": ["iphone"]}
            manifest = {"outcomes": {"iPhone device build": False}, "review": None,
                        "diagnostics": {"iPhone device build": ["Settings.swift:115:94: error: extra argument"]}}
            with patch.dict(os.environ, FACTORY_ALLOW_RETRY="true"):
                action, repair = factory.verification_retry(plan, manifest)
                self.assertEqual((action, repair["number"], repair["remote"]), ("repair", 7, self.head))
                self.assertEqual(repair["repair"]["diagnostics"], manifest["diagnostics"])
                self.pr["draft"] = False
                with self.assertRaisesRegex(ValueError, "factory draft changed"):
                    factory.verification_retry(plan, manifest)
            with patch.dict(os.environ, FACTORY_ALLOW_RETRY="false"):
                self.assertEqual(factory.verification_retry(plan, manifest), ("", {}))

    def test_review_handoff_pins_the_published_commit_across_runs(self):
        self.head = self.base
        pr = self.api("pulls", "POST", {"head": "codex/factory/issue-7", "body": "Closes #7"})
        selection = {"operation": "review", "number": 12, "head": self.head, "base": self.base,
                     "language": "de", "factory": True, "scenes": {"iphone": [], "macos": []}}
        for event in ("cockpit-review-initial", "cockpit-review-final"):
            with patch.object(factory, "api") as send:
                factory.dispatch({**selection, "suites": ["iphone"], "iphone_tests": []}, event)
                payload = {"plan": selection}
                send.assert_called_once_with("dispatches", "POST", {"event_type": event, "client_payload": payload})
            self.event.write_text(json.dumps({"action": event, "client_payload": payload}))
            self.output.write_text("")
            with patch.dict(os.environ, GITHUB_EVENT_NAME="repository_dispatch"), patch.object(
                    factory, "api", side_effect=self.api):
                factory.plan(self.repo)
                self.assertEqual(json.loads(self.output.read_text().splitlines()[0][5:]), selection)
        pr["head"]["sha"] = "b" * 40
        with patch.dict(os.environ, GITHUB_EVENT_NAME="repository_dispatch"), patch.object(
                factory, "api", side_effect=self.api), self.assertRaisesRegex(ValueError, "current PR head"):
            factory.plan(self.repo)

    def test_number_only_review_pins_the_head_at_start(self):
        self.head = self.base
        pr = self.api("pulls", "POST", {"head": "feature", "body": "Closes #7"})
        with patch.object(factory, "api", side_effect=self.api):
            comment_plan = self.plan("/cockpit-review", pr=True)
            self.event.write_text(json.dumps({"inputs": {"number": "12"}}))
            self.output.write_text("")
            with patch.dict(os.environ, GITHUB_EVENT_NAME="workflow_dispatch"):
                factory.plan(self.repo)
            selection = json.loads(self.output.read_text().splitlines()[0].removeprefix("plan="))
            self.assertEqual(selection, comment_plan)
            self.assertEqual((selection["number"], selection["head"]), (12, self.head))
            pr["head"]["sha"] = "b" * 40
            with self.assertRaisesRegex(ValueError, "current PR head"):
                factory.prepare_candidate(selection, self.directory("candidate"))
            with self.assertRaisesRegex(ValueError, "current PR head"):
                self.plan("/cockpit-review " + self.head, pr=True)

    def test_cli_receives_only_the_selected_key_in_an_isolated_read_only_session(self):
        executable = self.root / "codex"
        executable.write_text("""#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
home = Path(os.environ["CODEX_HOME"])
assert home.is_dir() and not (home / "auth.json").exists()
assert os.environ["CODEX_API_KEY"] == "synthetic-codex-key"
assert not {"OPENAI_API_KEY", "GH_TOKEN", "GITHUB_TOKEN", "OTHER_SERVICE_TOKEN"} & os.environ.keys()
assert all("synthetic-codex-key" not in arg for arg in args)
overrides = [args[index + 1] for index, arg in enumerate(args) if arg == "-c"]
assert "shell_environment_policy.ignore_default_excludes=false" in overrides
exclude = next(value for value in overrides if value.startswith("shell_environment_policy.exclude="))
assert all(name in exclude for name in
           ("CODEX_API_KEY", "OPENAI_API_KEY", "GH_TOKEN", "GITHUB_TOKEN", "CODEX_HOME"))
assert args[args.index("--sandbox") + 1] == "read-only"
assert args[-1] == "-" and sys.stdin.read() == "Inspect the approved scenario"
assert args[args.index("--image") + 1].endswith("before.png")
schema = json.loads(Path(args[args.index("--output-schema") + 1]).read_text())
assert schema["required"] == ["finding"]
Path(args[args.index("--output-last-message") + 1]).write_text('{"finding":"checked"}')
""")
        executable.chmod(0o755)
        workspace = self.directory("cli")
        environment = {"PATH": str(self.root) + os.pathsep + os.environ["PATH"],
                       "CODEX_API_KEY": "synthetic-codex-key", "OPENAI_API_KEY": "unused-openai-key",
                       "GH_TOKEN": "unused-github-token", "GITHUB_TOKEN": "unused-actions-token",
                       "OTHER_SERVICE_TOKEN": "unused-service-token"}
        with patch.dict(os.environ, environment):
            result = factory.ask_codex(self.repo, "Inspect the approved scenario", workspace,
                                       fields=["finding"], images=[self.root / "before.png"])
        self.assertEqual(result, {"finding": "checked"})
        self.assertEqual(list(workspace.glob("codex-home-*")), [])
        self.assertFalse((workspace / "response.txt").exists())

    def test_missing_codex_key_fails_at_the_inspect_review_entry_point(self):
        with patch.dict(os.environ, {"CODEX_API_KEY": " ", "FACTORY_PLAN": "{}"}), \
                patch.object(sys, "argv", ["factory.py", "inspect-review", str(self.root)]), \
                patch.object(factory, "inspect_review") as review:
            with self.assertRaisesRegex(factory.CodexConfigurationError,
                                        "COCKPIT_FACTORY_OPENAI_API_KEY"):
                factory.main()
        review.assert_not_called()

    def test_codex_response_cannot_publish_the_api_key(self):
        key = "synthetic-codex-key-that-must-not-escape"
        workspace = self.directory("leak")

        def execute(command, cwd, **options):
            self.assertTrue(all(key not in argument for argument in command))
            self.assertEqual(options["env"]["CODEX_API_KEY"], key)
            Path(command[command.index("--output-last-message") + 1]).write_text(key)

        with patch.dict(os.environ, CODEX_API_KEY=key), patch.object(factory, "run", side_effect=execute):
            with self.assertRaisesRegex(RuntimeError, "response was discarded") as error:
                factory.ask_codex(self.repo, "Inspect", workspace)
        self.assertNotIn(key, str(error.exception))
        self.assertFalse((workspace / "response.txt").exists())
        self.assertEqual(list(workspace.glob("codex-home-*")), [])

    def test_selected_scenes_compare_merge_base_and_head(self):
        fixture = self.repo / "src/reference/fixtures/synthetic.xml"
        fixture.parent.mkdir(parents=True)
        fixture.write_text("<client/>")
        factory.git(self.repo, "add", ".")
        factory.git(self.repo, "commit", "-qm", "base fixture")
        base = factory.git(self.repo, "rev-parse", "HEAD")
        factory.git(self.repo, "commit", "--allow-empty", "-qm", "new scene")
        head = factory.git(self.repo, "rev-parse", "HEAD")
        plan = {"base": base, "head": head, "scenes": {"macos": [["before-scene", "after-scene"]]},
                "language": "en"}

        def capture(source, platform, scenes, language, directory):
            directory.mkdir()
            image = directory / "scene.png"
            image.write_text(factory.git(source, "rev-parse", "HEAD") + " " + scenes[0])
            return {scenes[0]: image}

        result = self.directory("captures")
        with patch.object(factory, "suite_checks", return_value={}), patch.object(factory, "capture", capture):
            factory.verify(plan, result, self.directory("capture-work"))
        self.assertEqual((result / "macos-1-before.png").read_text(), base + " before-scene")
        self.assertEqual((result / "macos-1-after.png").read_text(), head + " after-scene")
        report = json.loads((result / "macos-manifest.json").read_text())
        self.assertEqual(report["outcomes"], {"macos screenshots": True})

    def test_rejects_missing_agent_acceptance_criteria(self):
        with patch.object(factory, "api", side_effect=self.api), patch.object(factory, "ask_codex", return_value={
                "specification": "Show age", "acceptance_criteria": " ", "comparison": "A quote"}):
            with self.assertRaisesRegex(ValueError, "Acceptance criteria"):
                factory.define(self.plan("/define"), self.root, self.root)
