import os
import subprocess
import tempfile

from tools.crap.changed import changed_lines_from_diff, git_changed_lines, span_intersects_changed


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
        changed = git_changed_lines("HEAD", cwd=repo)
        assert changed["Foo.swift"] == {2, 3}
