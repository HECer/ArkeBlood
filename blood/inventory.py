"""Audit test declarations in the immutable Rust tree without compiling Rust."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import re
import subprocess

BASE = "00edfa5389300ec144a1b2aa86dfda242087c554"
HERE = Path(__file__).resolve().parent
MARKER = r"^[[:space:]]*#\[([[:alnum:]_]+::)*test(\]|\()"
FUNCTION = r"^[[:space:]]*(pub(\([^)]*\))?[[:space:]]+)?(async[[:space:]]+)?fn[[:space:]]+"
# Links identify shared assertions. No case is automatically certified as ported.
LINKS = {
    "crates/core/src/pinyin.rs": {
        "the_table_reads_every_character_once": "Pinyin table covers the historical readings and leaves other scripts alone",
        "names_spell_in_full_pinyin_and_initials": "Han spellings retain punctuation, unknown characters and multiple readings",
        "polyphonic_characters_are_spelled_each_way": "Han spellings retain punctuation, unknown characters and multiple readings",
        "full_pinyin_initials_and_mixed_queries_match": "Pinyin matching keeps all text on one reading and applies filters to the real name",
    },
    "crates/app/src/explorer/menu/archive.rs": {
        "several_items_take_the_folder_name": "ZIP names use the common stem or the parent of mixed siblings",
        "items_of_one_name_keep_it": "ZIP names use the common stem or the parent of mixed siblings",
        "one_item_keeps_its_own_name": "ZIP names use the common stem or the parent of mixed siblings",
        "a_root_has_no_folder_name": "ZIP names use the common stem or the parent of mixed siblings",
    },
    "crates/core/src/index_service/merge_policy.rs": {
        "the_amount_grows_with_the_index": "merge threshold scales with snapshot size",
        "nothing_happens_below_the_amount": "merge waits until above the floor",
        "a_merge_waits_for_its_share_of_time": "merge duty cycle survives bursts",
        "a_merge_waits_for_idle_until_twice_the_amount": "busy merges require more than twice the threshold",
    },
    "crates/lang/src/lib.rs": {
        "codes_and_names_are_unique_and_english_is_there":
            "language identifiers and native labels are unique and round trip",
        "a_language_is_found_by_its_code_and_its_setting":
            "language identifiers and native labels are unique and round trip",
        "only_the_scripts_without_letters_to_underline_write_keys_after_the_text":
            "language identifiers and native labels are unique and round trip",
        "system_locales_map_to_languages":
            "locale scripts precede regions and unrecognized prefixes are rejected",
    },
    "crates/core/src/sort.rs": {
        "natural_order": "Explorer fallback order",
        "symbols_go_before_digits": "Explorer fallback order",
        "natural_handles_cjk": "Explorer fallback order",
    },
    "crates/core/src/wildcard.rs": {
        "detects_wildcards": "wildcard detection",
        "star_dot_star_matches_everything": "star_dot_star_matches_everything",
        "extension_and_prefix_patterns": "extension_and_prefix_patterns",
        "middle_star_and_question_mark": "middle_star_and_question_mark",
    },
    "crates/core/src/index_query.rs": {
        "wildcard_names_are_filters": "filename wildcards combine with extensions and other patterns",
        "parses_names_and_filters": "standalone filters target the result regardless of path position",
        "size_and_date_forms": "binary sizes decimals boundaries saturation and malformed values",
        "accepts_checks_every_filter": "size filters count bytes and ignore directories unless explicitly requested",
        "type_and_content_terms": "type aliases and repeated alternatives combine with quoted phrases",
    },
    "crates/app/src/tests/tabs_and_panes.rs": {
        "tabs_open_switch_and_close": "middle click inserts a background tab without a new read or a timeline entry",
        "ctrl_enter_opens_every_selected_folder": "selected folders open in listing order with the first in front",
        "ctrl_t_opens_typed_paths_recent_folders_and_splits":
            "empty chooser opens the current directory and split choice activates its target",
        "reopen_duplicate_and_close_other_tabs": "tab groups preserve pinned order, reopen position and never reuse ids",
    },
    "crates/app/src/tests/list_parity.rs": {
        "a_folder_selects_like_every_list": "local list clicks and keys reverse ranges from a fixed anchor",
        "search_results_select_like_every_list":
            "search list clicks and keys reverse ranges without enabling local commands",
    },
    "crates/app/src/tests/page_filter.rs": {
        "search_results_name_the_search_in_the_tab_and_path_bar":
            "window title follows committed tabs and searches without exposing the draft",
    },
    "crates/app/src/tests/tabs.rs": {
        "window_title_follows_the_active_tab":
            "window title follows committed tabs and searches without exposing the draft",
        "window_title_follows_the_active_pane_and_names_pages":
            "choosing a saved split side records that side in cross-tab history",
        "history_menu_jumps_back_and_keeps_forward_consistent":
            "history jumps preserve skipped visits in both directions",
        "history_menu_is_empty_without_history_and_capped":
            "history menu excludes empty directions and caps each list at fifteen",
        "a_history_menu_row_goes_to_its_folder_after_the_history_moved":
            "history rows follow visit IDs across navigation and ignore discarded branches",
        "a_history_jump_that_fails_leaves_the_timeline_alone":
            "failed history jump leaves the timeline alone",
        "history_jumps_and_the_timeline_round_trip_across_tabs":
            "history jumps and tab switches round trip across twelve steps",
        "a_pinned_tab_opens_other_folders_in_a_new_tab":
            "pinned tabs keep local history locked but allow cross-tab returns",
        "a_history_jump_on_the_other_side_of_a_split":
            "split history ignores another pane's rows and cancelled jumps",
        "up_from_a_pinned_tab_selects_where_it_came_from":
            "Up from a pinned tab selects the source folder and preserves the pin",
        "pinned_tabs_stay_first_and_survive_bulk_closes":
            "tab groups preserve pinned order, reopen position and never reuse ids",
        "ctrl_tab_and_ctrl_shift_tab_cycle_in_tab_order_and_wrap":
            "switching tabs restores only current names and rejects late reads and stale row actions",
    },
}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=HERE.parent).decode("utf-8")


def inventory():
    files = Counter()
    paths = git("ls-tree", "-r", "--name-only", "-z", BASE).split("\0")
    for path in paths:
        if path.endswith(".rs"):
            parts = path.split("/")
            area = "/".join(parts[:2]) if parts[0] == "crates" else parts[0]
            files[area] += 1
    cases = defaultdict(list)
    pending = {}
    rows = git("grep", "--no-color", "-n", "-E", "-e", MARKER, "-e", FUNCTION, BASE, "--", "*.rs")
    for row in rows.splitlines():
        _, path, line, text = row.split(":", 3)
        if text.strip().startswith("#"):
            if path in pending:
                raise ValueError(f"Unresolved test at {path}:{pending[path]}")
            pending[path] = line
        elif path in pending:
            name = re.search(r"\bfn\s+(\$?\w+)", text)
            if not name or int(line) - int(pending[path]) > 25:
                raise ValueError(row)
            cases[path].append((pending.pop(path), name[1]))
    if pending:
        raise ValueError(pending)
    return files, cases


def render(files, cases):
    tests = {}
    for file in sorted(HERE.glob("*.blood")):
        for name in re.findall(r'^test "([^"]+)"', file.read_text(encoding="utf-8"), re.M):
            tests[name] = file.name
    templates = sum(name.startswith("$") for rows in cases.values() for _, name in rows)
    lines = [
        "# Historical test inventory", "",
        f"Generated by [inventory.py](inventory.py) from Git commit `{BASE}`.", "",
        "Counts are source declarations marked with a test attribute. Conditional and",
        f"ignored cases are included, as are {templates} macro templates with variable names.",
        "Macro expansions, runtime repetitions, external",
        "scripts and platform-specific execution counts require separate verification.",
        "The third_party, tools and web rows are separate from application crates.", "",
        "| Source | Rust files | Files with tests | Test declarations |",
        "| --- | ---: | ---: | ---: |",
    ]
    for area in sorted(files):
        group = [rows for path, rows in cases.items() if path.startswith(area + "/")]
        lines.append(f"| {area} | {files[area]} | {len(group)} | {sum(map(len, group))} |")
    lines += [f"| Total | {sum(files.values())} | {len(cases)} | {sum(map(len, cases.values()))} |",
              "", "## Partial behavior links", "",
              "Each row links related assertions. Keyboard dispatch, UI layout and platform",
              "effects still need independent checks. Missing links mean unreviewed.", ""]
    for path, links in LINKS.items():
        for rust, blood in links.items():
            locations = [line for line, name in cases[path] if name == rust]
            if len(locations) != 1 or blood not in tests:
                raise ValueError((path, rust, blood))
            url = f"https://github.com/HECer/ArkeBlood/blob/{BASE}/{path}#L{locations[0]}"
            lines.append(f"- [{rust}]({url}) → [{blood}]({tests[blood]})")
    lines += ["", "## Modules", "",
              "Run `python inventory.py --list tabs_and_panes` from this directory",
              "to expand matching source paths into individual test names and lines.", "",
              "| Module | Declarations |", "| --- | ---: |"]
    for path, rows in sorted(cases.items()):
        lines.append(f"| {path} | {len(rows)} |")
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--list", metavar="PATH_FRAGMENT")
    mode.add_argument("--write", action="store_true")
    args = parser.parse_args()
    files, cases = inventory()
    if args.list is not None:
        for path, entries in cases.items():
            if args.list in path:
                for line, name in entries:
                    print(f"{path}:{line} {name}")
        return
    report = render(files, cases)
    target = HERE / "RUST_TESTS.md"
    if args.write:
        target.write_bytes(report.encode())
    if target.read_text(encoding="utf-8") != report:
        raise SystemExit("Inventory outdated. Run the InventoryUpdate suite.")
    print(f"Verified {sum(map(len, cases.values()))} declarations in {len(cases)} modules")


if __name__ == "__main__":
    main()
