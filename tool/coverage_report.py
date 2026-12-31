"""Estimate feature breadth from Flutter LCOV files from the same revision."""

import sys
from pathlib import Path

# Representative implementation files per REVIEW-3.1 row and 3.2 guide area.
# Require the threshold in EACH file so large shared screens cannot hide gaps.
_AREAS = {
    "A01": "account_setup browser_login token_login",
    "A02": "provider_connections",
    "A03": "dashboard notification_targets",
    "A04": "quick_find find_actions",
    "A05": "avatar preferences profile interface_detail",
    "A06": "account_activity",
    "A07": "service_access workspace_tools",
    "A08": "ssh/key_manager connect_device",
    "A09": "alerts alert_editor thresholds",
    "A10": "account_activity",
    "D01": "drives resource_access",
    "D02": "tree_search drives",
    "D03": "drive_sizes storage_map",
    "D04": "file_review file_transfer",
    "D05": "drive_transfers file_exchange",
    "D06": "document_editor document_merge",
    "D07": "archive_target drive_services",
    "D08": "drive_metadata share_departure",
    "D09": "sync_monitor drive_services",
    "D10": "trash_selection",
    "J01": "catalog",
    "J02": "private_apps catalog_management",
    "J03": "catalog",  # registryHelp and images live in the shared catalog
    "J04": "machine_picker",
    "J05": "job_components job_inputs",
    "J06": "advanced_settings launch_presets",
    "J07": "provider_form",
    "J08": "storage_sources folder_browser",
    "J09": "binding_picker resource_quote",
    "J10": "resources",
    "J11": "firewall_editor network_options",
    "J12": "jobs job_selection past_jobs",
    "J13": "stop_job runtime_editor job_selection",
    "J14": "job telemetry_plot",
    "J15": "terminal remote_desktop provider_terminal",
    "J16": "virtual_machines",
    "J17": "stack_actions stack_progress",
    "R01": "allocations allocation",
    "R02": "usage_scope usage_compare",
    "R03": "usage_detail",
    "R04": "resources resource_quote",
    "R05": "members invitation_links",
    "R06": "grant_application grant_form",
    "R07": "grant_history grant_revision",
    "R08": "grant_renewal renewal_wizard",
    "AI01": "workspace_ai chat_settings",
    "AI02": "model_comparison",
    "AI03": "playground",
    "AI04": "chat_sidebar chat_history provider_composer",
    "AI05": "provider_draft",
    "AI06": "provider_uploads",
    "AI07": "provider_composer",
    "AI08": "provider_transcript",
    "AI09": "provider_controls",
    "AI10": "mcp_router agent",
    "AI11": "chat_results",
    "AI12": "playground provider_inputs",
    "AI13": "context_window",
    "AI14": "provider_inputs",
    "AI15": "model_library embedded_chat",
    "G01": "onboarding",
    "G02": "guides",
    "G03": "guided_flows",
}


def _read(paths):
    lines = {}
    root = Path(__file__).resolve().parents[1]
    for path in paths:
        name = None
        for line in Path(path).read_text().splitlines():
            if line.startswith("SF:"):
                source = (root / line[3:].replace("\\", "/")).resolve()
                name = None
                if source.is_relative_to(root / "lib") and source.suffix == ".dart":
                    name = source.relative_to(root / "lib").with_suffix("").as_posix()
            elif name and line.startswith("DA:"):
                number, count, *_ = line[3:].split(",")
                data = lines.setdefault(name, {})
                data[number] = data.get(number, False) or int(count) > 0
    return {name: (sum(data.values()), len(data)) for name, data in lines.items()}


def _main(paths):
    if not paths:
        sys.exit("Usage: python3 tool/coverage_report.py coverage/lcov.info [...]")
    stats = _read(paths)
    if not stats:
        sys.exit("No project lib/ lines found")
    hits, total = map(sum, zip(*stats.values()))
    print(f"Dart lines: {hits}/{total} ({hits / total:.2%})")
    untouched = sorted(k for k, (h, _) in stats.items() if not h)
    print("Unexecuted:", ", ".join(untouched) or "none")
    for name in (
        "device_auth",
        "provider_table",
        "remote_desktop",
        "ssh/native_session",
        "stack_progress",
        "home_navigation",
        "home_layout",
        "home_data",
        "home_jobs",
        "home_sharing",
        "sharing_controller",
        "live_refresh_controller",
        "workspace_directory",
        "active_jobs_controller",
        "job_search",
        "workspace_controller",
        "workspace_loader",
        "delivery_journal",
        "transcript_store",
        "sample_window",
    ):
        if name in stats:
            hit, count = stats[name]
            print(f"{name}: {hit}/{count} ({hit / count:.1%})")
        else:
            print(f"{name}: missing")
    scores = []
    for area, names in _AREAS.items():
        scores.append(
            min(h / n for h, n in (stats.get(name, (0, 1)) for name in names.split()))
        )
        print(
            area,
            *(
                f"{name}={stats[name][0]}/{stats[name][1]}"
                if name in stats
                else f"{name}=missing"
                for name in names.split()
            ),
        )
    gaps = [area for area, score in zip(_AREAS, scores) if score < 0.5]
    print("Below 50%:", ", ".join(gaps) or "none")
    for threshold in (0.5, 0.8):
        count = sum(score >= threshold for score in scores)
        print(
            f"Areas at >= {threshold:.0%} in every mapped file: "
            f"{count}/{len(scores)} ({count / len(scores):.1%})"
        )


if __name__ == "__main__":
    _main(sys.argv[1:])
