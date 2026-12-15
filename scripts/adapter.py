"""Map a local provider event on stdin into a MergeMate task. No network or shell."""
import argparse
import json
import os
import subprocess
import sys

FIELDS = {
    "GitLab": "object_attributes.status",
    "Jenkins": "build.status",
    "CircleCI": "workflow.status",
    "Azure": "resource.result",
    "Vercel": "type",
    "Sentry": "action",
    "Linear": "data.state.type",
    "Jira": "issue.fields.status.statusCategory.key",
    "Claude": "hook_event_name",
    "Codex": "type",
}
STATES = {
    "done": "success successful succeeded completed done fixed resolved deployment.succeeded deployment.ready stop agent-turn-complete",
    "running": "running started created_build deployment.created in_progress inprogress propagated pretooluse",
    "needs_input": "notification permissionrequest pending waiting manual blocked review",
    "failed": "failed failure error errored deployment.error created triggered",
    "closed": "canceled cancelled aborted ignored archived deployment.canceled",
}
def normalize(provider, payload):
    value = payload
    for part in FIELDS[provider].split("."):
        if not isinstance(value, dict):
            raise ValueError("Unknown event structure")
        value = value.get(part)
    if provider == "Sentry" and value == "created":
        return "failed"
    if provider == "Linear" and value == "completed":
        return "done"
    for name, aliases in STATES.items():
        if str(value).lower() in aliases.split():
            return name
    raise ValueError("Unsupported status. No event written.")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("provider", choices=FIELDS)
    parser.add_argument("repo")
    parser.add_argument("task")
    parser.add_argument("--pr", type=int)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    try:
        state = normalize(args.provider, json.load(sys.stdin))
    except ValueError:
        sys.exit("Unsupported payload. No event written.")
    cmd = [os.environ.get("MERGEMATE_CLI", "mergemate"), "report",
           args.repo, args.provider, args.task, state]
    if args.pr is not None:
        cmd.append(str(args.pr))
    if args.dry_run:
        print(json.dumps(cmd[1:]))
    else:
        subprocess.run(cmd, check=True)
