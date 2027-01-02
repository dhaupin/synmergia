from __future__ import annotations

from pathlib import Path

from scripts import task_ids
from scripts.task_ids import (
    GitHubScan,
    LocalState,
    TaskRow,
    canonical_lane,
    check_github,
    check_local,
    collect_local,
    legacy_duplicates,
    main,
    parse_task_rows,
)


def test_canonical_lane_accepts_syn_and_legacy_labels():
    assert canonical_lane("SYN") == "SYN"
    assert canonical_lane("syn") == "SYN"
    assert canonical_lane("SQL") == "SQL"
    assert canonical_lane("Performance") == "PERF"
    assert canonical_lane("perf") == "PERF"
    assert canonical_lane("Reliability") == "REL"
    assert canonical_lane("Routing") == "ROUTING"
    assert canonical_lane(None) is None


def test_parse_task_key_lines_and_legacy_table_rows():
    rows = parse_task_rows(
        "Task key: T001-SYN-ABCDE\n"
        "- Task key: T002-SYN-FGHJK\n"
        "Task key: T003-SYN\n"
        "| T004 - SYN | done |\n"
        "| T005 | done |\n"
    )
    assert [(row.number, row.lane, row.nonce) for row in rows] == [
        (1, "SYN", "ABCDE"),
        (2, "SYN", "FGHJK"),
        (3, "SYN", None),
        (4, "SYN", None),
        (5, None, None),
    ]
    assert rows[0].key == "T001-SYN-ABCDE"
    assert rows[1].key == "T002-SYN-FGHJK"
    assert rows[2].base_key == "T003-SYN"
    assert rows[2].key == "T003-SYN"


def test_collect_local_reads_task_keys_and_artifacts(tmp_path: Path):
    (tmp_path / "labs/reports").mkdir(parents=True)
    (tmp_path / "artifacts").mkdir()
    (tmp_path / "labs/TASKS.md").write_text(
        "## 2026-12-19b -- adoption\nTask key: T001-SYN-ABCDE\n"
    )
    (tmp_path / "artifacts/T001_SYN_ABCDE_receipt.png").write_text("")
    (tmp_path / "labs/reports/T002_SYN_FGHJK_REPORT.md").write_text(
        "# T002-SYN-FGHJK\n"
    )

    state = collect_local(tmp_path)

    assert state.ids == {1, 2}
    assert state.keys == {"T001-SYN-ABCDE"}
    assert state.artifacts[1] == ["artifacts/T001_SYN_ABCDE_receipt.png"]
    assert state.artifacts[2] == ["labs/reports/T002_SYN_FGHJK_REPORT.md"]


def test_collect_local_accepts_a_custom_task_log(tmp_path: Path):
    tasks = tmp_path / "TASKS.md"
    tasks.write_text("Task key: T001-SYN-ABCDE\n")

    state = collect_local(tmp_path, tasks_path=tasks)

    assert state.ids == {1}
    assert state.keys == {"T001-SYN-ABCDE"}


def test_check_local_rejects_artifacts_missing_from_tasks(tmp_path: Path):
    (tmp_path / "labs/reports").mkdir(parents=True)
    (tmp_path / "labs/TASKS.md").write_text("Task key: T001-SYN-ABCDE\n")
    (tmp_path / "labs/reports/T003_SYN_MNPQR_HIDDEN.md").write_text("# hidden\n")

    errors = check_local(collect_local(tmp_path))

    assert any("T003" in error and "TASKS.md" in error for error in errors)


def test_check_local_reads_a_mention_from_the_store(tmp_path: Path):
    (tmp_path / "labs/reports").mkdir(parents=True)
    (tmp_path / "labs/tasks/log").mkdir(parents=True)
    (tmp_path / "labs/TASKS.md").write_text("# retired\n\nSee labs/tasks/.\n")
    (tmp_path / "labs/reports/T003_SYN_MNPQR_RECEIPT.md").write_text("# r\n")
    (tmp_path / "labs/tasks/log/2026-12-31.md").write_text(
        "## 2026-12-31 -- round\nTask key: T003-SYN-MNPQR\n"
    )

    state = collect_local(tmp_path)

    assert state.rows == []
    assert check_local(state) == []


def test_check_local_rejects_duplicate_key_and_missing_lane():
    state = LocalState(
        tasks_text="",
        rows=[
            TaskRow(1, "SYN", 1, "ABCDE"),
            TaskRow(1, "SYN", 2, "ABCDE"),
            TaskRow(2, None, 3),
            TaskRow(3, "SYN", 4),
        ],
    )

    errors = check_local(state)

    assert any("duplicate task key T001-SYN-ABCDE" in error for error in errors)
    assert any("T002 at line 3 lacks a lane suffix" in error for error in errors)
    assert any("T003-SYN at line 4 lacks a nonce suffix" in error for error in errors)


def test_check_local_rejects_duplicate_base_with_distinct_nonces():
    state = LocalState(
        tasks_text="",
        rows=[
            TaskRow(1, "SYN", 1, "ABCDE"),
            TaskRow(1, "SYN", 2, "FGHJK"),
        ],
    )

    errors = check_local(state)

    assert any("duplicate task base T001-SYN" in error for error in errors)


def test_next_asks_the_mint_door_and_prints_its_answer(monkeypatch, capsys):
    """Allocation is the store CLI's, not this script's."""
    monkeypatch.setattr(
        task_ids, "MINT_RUNNER", lambda lane, root: "T0G3ZZ-SYN-ABCDE"
    )

    assert main(["next", "--lane", "syn"]) == 0
    captured = capsys.readouterr()
    assert captured.out.strip() == "T0G3ZZ-SYN-ABCDE"


def test_next_calls_the_sanctioned_door(monkeypatch):
    seen = []

    def runner(lane, root):
        seen.append((lane, root))
        return "T0G3ZZ-SYN-ABCDE"

    monkeypatch.setattr(task_ids, "MINT_RUNNER", runner)
    assert task_ids.mint_key("syn", Path("/tmp")) == "T0G3ZZ-SYN-ABCDE"
    assert seen == [("SYN", Path("/tmp"))]
    assert task_ids.MINT_COMMAND == (
        "npx",
        "--yes",
        "@creadev.org/tasks",
        "mint",
        "--lane",
    )


def test_next_never_numbers_from_the_retired_board(monkeypatch, tmp_path, capsys):
    """A board that still held T900 must not steer allocation (the defect)."""
    (tmp_path / "labs").mkdir(parents=True)
    (tmp_path / "labs/TASKS.md").write_text("| T900 | done |\n")
    monkeypatch.setattr(
        task_ids, "MINT_RUNNER", lambda lane, root: "T0G3ZZ-SYN-ABCDE"
    )

    assert main(["--root", str(tmp_path), "next", "--lane", "SYN"]) == 0
    captured = capsys.readouterr()
    assert captured.out.strip() == "T0G3ZZ-SYN-ABCDE"


def test_next_refuses_a_key_the_board_already_claims(monkeypatch, tmp_path, capsys):
    """The guard: `next` fails rather than print an id the board already spends."""
    (tmp_path / "labs/tasks").mkdir(parents=True)
    (tmp_path / "labs/tasks/SYN.md").write_text(
        "| T0G3ZZ-SYN-ABCDE | a row | done | me | 2027-01-02 | #1 |\n"
    )
    monkeypatch.setattr(
        task_ids, "MINT_RUNNER", lambda lane, root: "T0G3ZZ-SYN-ABCDE"
    )

    assert main(["--root", str(tmp_path), "next", "--lane", "SYN"]) == 2
    captured = capsys.readouterr()
    assert "already spends" in captured.err
    assert captured.out.strip() == ""


def test_next_refuses_when_the_door_answers_garbage(monkeypatch, capsys):
    monkeypatch.setattr(task_ids, "MINT_RUNNER", lambda lane, root: "not-a-key")

    assert main(["next", "--lane", "SYN"]) == 2
    captured = capsys.readouterr()
    assert "not a task key" in captured.err
    assert captured.out.strip() == ""


def test_the_mint_door_reports_a_missing_npx(monkeypatch):
    def missing(*_args, **_kwargs):
        raise FileNotFoundError("npx")

    monkeypatch.setattr(task_ids.subprocess, "run", missing)
    try:
        task_ids._run_mint("SYN", Path("/tmp"))
    except task_ids.MintError as error:
        assert "npx is not on PATH" in str(error)
    else:
        raise AssertionError("a missing door was accepted")


def test_legacy_duplicates_reports_sessions_and_rounds():
    text = (
        "## 2026-12-15c -- round 136: a\n"
        "## 2026-12-15c -- round 139: b\n"
        "## 2026-12-19 -- round 15: c\n"
        "## 2026-12-19 -- round 15: d\n"
    )

    found = legacy_duplicates(text)

    assert [(item.kind, item.value, item.lines) for item in found] == [
        ("session id", "2026-12-15c", (1, 2)),
        ("session id", "2026-12-19", (3, 4)),
        ("round number", "15", (3, 4)),
    ]


def test_qualified_terrain_round_is_not_a_session_round():
    text = (
        "## 2026-12-05y -- round 15: the session\n"
        "## 2026-12-19d -- terrain round 15: the feature series\n"
    )

    assert legacy_duplicates(text) == []


def test_legacy_duplicates_are_a_report_not_a_check_error():
    state = LocalState(
        tasks_text="## 2026-12-15c -- round 136: a\n"
        "## 2026-12-15c -- round 139: b\n",
        rows=[],
    )

    assert check_local(state) == []
    assert len(legacy_duplicates(state.tasks_text)) == 1


def test_check_github_rejects_an_undeclared_artifact():
    state = LocalState(rows=[TaskRow(1, "SYN", 1, "ABCDE")], ids={1})
    scan = GitHubScan(
        prs=[
            {
                "number": 149,
                "title": "syn: filtered search (T002-SYN-FGHJK)",
                "body": "",
                "files": [
                    {"path": "labs/reports/T002_SYN_FGHJK_REPORT.md"},
                    {"path": "labs/reports/T003_SYN_MNPQR_HIDDEN.md"},
                ],
            }
        ]
    )

    errors = check_github(state, scan)

    assert any("PR #149 adds a T003 artifact" in error for error in errors)


def test_check_github_rejects_a_key_already_in_tasks():
    state = LocalState(rows=[TaskRow(1, "SYN", 1, "ABCDE")], ids={1})
    scan = GitHubScan(
        prs=[
            {
                "number": 151,
                "title": "syn: duplicate (T001-SYN-ABCDE)",
                "body": "",
                "files": [],
            }
        ]
    )

    errors = check_github(state, scan)

    assert any("already used in TASKS.md" in error for error in errors)


def test_check_github_requires_a_nonce_for_new_keys():
    state = LocalState(rows=[TaskRow(1, "SYN", 1, "ABCDE")], ids={1})
    scan = GitHubScan(
        prs=[
            {
                "number": 152,
                "title": "syn: missing nonce (T002-SYN)",
                "body": "",
                "files": [],
            }
        ]
    )

    errors = check_github(state, scan)

    assert any("without a nonce suffix" in error for error in errors)


def test_check_github_accepts_a_new_full_key():
    state = LocalState(rows=[TaskRow(1, "SYN", 1, "ABCDE")], ids={1})
    scan = GitHubScan(
        prs=[
            {
                "number": 153,
                "title": "syn: new work (T002-SYN-FGHJK)",
                "body": "",
                "files": [],
            }
        ]
    )

    assert check_github(state, scan) == []


def test_repository_task_log_is_clean_for_new_keys():
    root = Path(__file__).resolve().parent.parent

    state = collect_local(root)

    assert check_local(state) == []
    # The board is a pointer since 2026-12-31; the store holds the work.
    assert state.rows == []
    assert (root / "labs/tasks/tasks.config.json").is_file()


def test_a_lane_tag_is_a_lane_segment_not_a_hex_chunk():
    """`SYN-SCALE` is the lane plus the work; the nonce is still the last 5."""
    rows = parse_task_rows(
        "Task key: T001-SYN-SCALE-ABCDE\n"
        "Task key: T002-SYN-ART\n"
        "| T003 - SYN-UX-FGHJK | done |\n"
    )
    assert [(row.number, row.lane, row.nonce) for row in rows] == [
        (1, "SYN-SCALE", "ABCDE"),
        (2, "SYN-ART", None),
        (3, "SYN-UX", "FGHJK"),
    ]
    assert rows[0].key == "T001-SYN-SCALE-ABCDE"
    assert rows[0].base_key == "T001-SYN-SCALE"
    assert canonical_lane("syn-scale") == "SYN-SCALE"


def test_a_round_log_is_read_from_the_day_directory(tmp_path: Path):
    """The log is one file per round under `log/<date>/`, so a mention there counts."""
    (tmp_path / "labs/reports").mkdir(parents=True)
    (tmp_path / "labs/tasks/log/2026-12-31").mkdir(parents=True)
    (tmp_path / "labs/TASKS.md").write_text("# retired\n\nSee labs/tasks/.\n")
    (tmp_path / "labs/reports/T003_SYN_MNPQR_RECEIPT.md").write_text("# r\n")
    (tmp_path / "labs/tasks/log/2026-12-31/T003-SYN-MNPQR.md").write_text(
        "# T003-SYN-MNPQR -- round\n\nThe receipt is T003-SYN-MNPQR.\n"
    )

    state = collect_local(tmp_path)

    assert check_local(state) == []
