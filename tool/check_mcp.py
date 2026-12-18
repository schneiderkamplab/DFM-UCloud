"""Read-only local UCloud MCP check. Run with python3 tool/check_mcp.py PORT."""
import argparse
import getpass
import http.client
import json
import re
import sys


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", type=int)
    parser.add_argument("--gpu", nargs=3, metavar=("MODEL", "GPUS_PER_NODE", "NODES"))
    parser.add_argument("--project", help="Shared workspace ID, used only in this client session")
    options = parser.parse_args()
    port = options.port
    if not 1024 <= port <= 65535 or not sys.stdin.isatty():
        raise ValueError("Expected an unprivileged port and an interactive terminal")
    key = getpass.getpass("Paste UCloud MCP key (hidden), then press Return: ").strip()
    if not re.fullmatch(r"[a-zA-Z0-9_-]{43}=", key):
        raise ValueError("Invalid key format")
    headers = {"Authorization": f"Bearer {key}", "Content-Type": "application/json",
               "Accept": "application/json, text/event-stream"}
    seq = 0

    def rpc(method, params=None, notify=False):
        nonlocal seq
        seq += 1
        data = {"jsonrpc": "2.0", "method": method, "params": params or {}}
        if not notify:
            data["id"] = seq
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=30)
        try:
            conn.request("POST", "/mcp", json.dumps(data), headers)
            response = conn.getresponse()
            if response.status != (202 if notify else 200):
                print("HTTP", response.status)
                raise RuntimeError()
            if method == "initialize" and response.getheader("Mcp-Session-Id"):
                headers["Mcp-Session-Id"] = response.getheader("Mcp-Session-Id")
            if notify:
                return
            result = json.loads(response.read(2**20))
            if result.get("id") != seq or "result" not in result:
                raise RuntimeError()
            return result["result"]
        finally:
            conn.close()

    info = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                              "clientInfo": {"name": "local-check", "version": "1"}})
    if info["serverInfo"]["name"] != "ucloud-app":
        raise RuntimeError()
    headers["MCP-Protocol-Version"] = info["protocolVersion"]
    rpc("notifications/initialized", notify=True)
    names = {t["name"] for t in rpc("tools/list")["tools"]}
    print("MCP connected.", len(names), "tools.")
    print(", ".join(sorted(n for n in names if re.fullmatch("ucloud_[a-z_]+", n))))

    def read(name, **args):
        reply = rpc("tools/call", {"name": name, "arguments": args})
        if reply.get("isError"):
            print(name, "unavailable")
            return None
        return json.loads(reply["content"][0]["text"])

    if "ucloud_projects" in names:
        listing = read("ucloud_projects")
        print("Shared workspaces:", len(listing["projects"]))
        target = options.project or listing["selectedProjectId"]
        selected = read("ucloud_select_project", projectId=target)
        if not selected or selected["projectId"] != target or read("ucloud_projects")["selectedProjectId"] != target:
            raise RuntimeError("Project selection failed")
        print("Session project selection OK.")
    elif options.project or options.gpu:
        print("This server lacks project tools.")
        raise RuntimeError()
    if options.gpu:
        model, count, nodes = options.gpu
        report = read("ucloud_machine_availability", gpuType=model, gpusPerNode=int(count), nodes=int(nodes))
        if not report:
            raise RuntimeError()
        print("Matching products:", len(report["matches"]))
        for match in report["matches"]:
            print(match["product"]["id"], match["availability"],
                  "Visible queued for product:", match["queuedSameProduct"],
                  "Same node count:", match["queuedSameProductAndNodes"])
    workspace = read("ucloud_workspace")
    if workspace:
        print("Workspace snapshot OK. Demo:", bool(workspace.get("demo")))
    jobs = (read("ucloud_jobs") or {}).get("jobs")
    if jobs is not None:
        print("Running:", sum(j.get("state") == "RUNNING" for j in jobs),
              "Queued:", sum(j.get("state") == "IN_QUEUE" for j in jobs))
    for name, field in [("ucloud_allocations", "allocations"), ("ucloud_machines", "machines")]:
        if name in names:
            result = read(name)
            if result:
                print(field, len(result[field]))
    if jobs and "ucloud_job_details" in names:
        job = next((j for j in jobs if j.get("state") == "RUNNING"), jobs[0])
        detail = read("ucloud_job_details", jobId=job["id"])
        if detail:
            connections = detail["connections"]
            print("Job detail OK. Ports:", len(connections["ports"]),
                  "SSH port present:", bool(connections.get("sshPort")),
                  "Public IP count:", len(connections["publicIps"]))
    print("Read-only check complete.")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print("Check failed.", type(exc).__name__)
        sys.exit(1)
