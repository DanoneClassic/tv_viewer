import os
import subprocess
import tempfile

from tools.crap.changed import (
    changed_lines_from_diff,
    git_changed_lines,
    lines_for_file,
    span_intersects_changed,
)


UNIFIED_DIFF = """\
diff --git a/mac/Sources/Foo.swift b/mac/Sources/Foo.swift
index 1111111..2222222 100644
--- a/mac/Sources/Foo.swift
+++ b/mac/Sources/Foo.swift
@@ -10,0 +11,2 @@ func existing() {
+    let a = 1
+    let b = 2
@@ -30,2 +33,1 @@ func other() {
-    let old = 1
+    let new = 1
diff --git a/tv/domain/Bar.kt b/tv/domain/Bar.kt
index 3333333..4444444 100644
--- a/tv/domain/Bar.kt
+++ b/tv/domain/Bar.kt
@@ -5,3 +5,0 @@ fun removed() {
-    println("a")
-    println("b")
-    println("c")
"""


def test_changed_lines_from_diff_maps_file_to_added_line_numbers():
    changed = changed_lines_from_diff(UNIFIED_DIFF)
    assert changed["mac/Sources/Foo.swift"] == {11, 12, 33}


def test_changed_lines_from_diff_marks_anchor_line_for_pure_deletions():
    changed = changed_lines_from_diff(UNIFIED_DIFF)
    # A pure deletion (+5,0) has no new lines; the anchor line is still
    # reported so a function whose body shrank still shows as changed.
    assert 5 in changed["tv/domain/Bar.kt"]


def test_span_intersects_changed_true_when_a_changed_line_is_in_range():
    assert span_intersects_changed({11, 12, 33}, start_line=1, end_line=15) is True


def test_span_intersects_changed_false_when_no_overlap():
    assert span_intersects_changed({11, 12, 33}, start_line=40, end_line=50) is False


def test_git_changed_lines_reads_a_real_repo_diff():
    with tempfile.TemporaryDirectory() as repo:
        run = lambda *args: subprocess.run(args, cwd=repo, check=True, capture_output=True)
        run("git", "init", "-q")
        run("git", "config", "user.email", "test@example.com")
        run("git", "config", "user.name", "Test")
        path = os.path.join(repo, "Foo.swift")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("func a() {}\nfunc b() {}\n")
        run("git", "add", "Foo.swift")
        run("git", "commit", "-q", "-m", "initial")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("func a() {}\nfunc b() { return 1 }\nfunc c() {}\n")
        run("git", "add", "Foo.swift")
        run("git", "commit", "-q", "-m", "second")
        changed = git_changed_lines("HEAD~1", cwd=repo)
        assert changed["Foo.swift"] == {2, 3}


def test_git_changed_lines_diffs_against_the_merge_base_not_the_moved_ref():
    # Reproduces the bug: `main` keeps moving after the branch point, so a
    # plain two-dot diff against `main` also picks up main's own later
    # commits (they show up as a difference between main's tree and the
    # branch's working tree even though the branch never touched them).
    # Diffing from merge-base(ref, HEAD)...HEAD isolates the branch's own
    # changes.
    with tempfile.TemporaryDirectory() as repo:
        run = lambda *args: subprocess.run(args, cwd=repo, check=True, capture_output=True)
        path = os.path.join(repo, "Foo.kt")

        def write(text):
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(text)

        run("git", "init", "-q")
        run("git", "config", "user.email", "test@example.com")
        run("git", "config", "user.name", "Test")
        write("fun a() {}\nfun b() {}\nfun c() {}\n")
        run("git", "add", "Foo.kt")
        run("git", "commit", "-q", "-m", "base")
        default_branch = subprocess.run(
            ["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=repo, check=True, capture_output=True, text=True
        ).stdout.strip()

        run("git", "checkout", "-q", "-b", "feature")
        write("fun a() { return 1 }\nfun b() {}\nfun c() {}\n")
        run("git", "commit", "-q", "-am", "feature change")

        run("git", "checkout", "-q", default_branch)
        write("fun a() {}\nfun b() {}\nfun c() { return 3 }\n")
        run("git", "commit", "-q", "-am", "main advances")

        run("git", "checkout", "-q", "feature")
        changed = git_changed_lines(default_branch, cwd=repo)
        # The feature branch's own edit (line 1) is changed...
        assert 1 in changed["Foo.kt"]
        # ...but main's unrelated later edit (line 3) is not.
        assert 3 not in changed.get("Foo.kt", set())


def test_lines_for_file_matches_exact_path():
    changed = {"mac/Sources/Foo.swift": {5, 6}}
    assert lines_for_file(changed, "mac/Sources/Foo.swift") == {5, 6}


def test_lines_for_file_matches_a_jacoco_style_short_path_by_suffix():
    # JaCoCo reports `<package>/<sourcefilename>` (e.g.
    # `dev/tvcast/protocol/FrameReassembler.kt`), a suffix of the real
    # repo-relative path `git diff` reports
    # (`tv/protocol/src/main/kotlin/dev/tvcast/protocol/FrameReassembler.kt`).
    changed = {"tv/protocol/src/main/kotlin/dev/tvcast/protocol/FrameReassembler.kt": {12}}
    assert lines_for_file(changed, "dev/tvcast/protocol/FrameReassembler.kt") == {12}


def test_lines_for_file_does_not_match_an_unrelated_file_with_a_similar_suffix():
    changed = {"tv/protocol/src/main/kotlin/dev/tvcast/protocol/XFrameReassembler.kt": {12}}
    assert lines_for_file(changed, "dev/tvcast/protocol/FrameReassembler.kt") == set()


def test_lines_for_file_returns_empty_set_when_nothing_matches():
    assert lines_for_file({"a.kt": {1}}, "b.kt") == set()
