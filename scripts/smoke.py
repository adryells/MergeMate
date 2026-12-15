"""Offline checks for the packaged CLI and MCP transport."""
import json
import subprocess
import sys
from adapter import normalize, FIELDS

cli = sys.argv[1]
def run(*args):
    return subprocess.check_output([cli,*args,"--demo","--json"],text=True)
for cmd in ["status","inbox","failures","deployments"]:
    assert json.loads(run(cmd))
assert "demo-0" in run("context","1042")
cases = [
 ("initialize", {"protocolVersion":"2025-06-18"}),
 ("tools/list", {}),
 ("tools/call", {"name":"inbox"}),
 ("tools/call", {"name":"context","arguments":{"repo":"orbit/studio","number":1042}}),
 ("tools/call", {"name":"context","arguments":{"repo":"not/allowed","number":1042}}),
 ("tools/call", {"name":"merge"}),
]
lines="".join(json.dumps(dict(jsonrpc="2.0",id=i,method=k,params=v))+"\n" for i,(k,v) in enumerate(cases))
output=subprocess.check_output([cli,"mcp","--demo"],text=True,input=lines)
a=list(map(json.loads,output.splitlines()))
assert len(a)==len(cases)
assert all(x["annotations"]["readOnlyHint"] for x in a[1]["result"]["tools"])
assert "1042" in a[2]["result"]["content"][0]["text"]
assert "demo-0" in a[3]["result"]["content"][0]["text"]
assert a[4]["result"]["isError"] and "error" in a[5]
for provider,path in FIELDS.items():
    obj="failed"
    for part in reversed(path.split(".")):
        obj={part:obj}
    assert normalize(provider,obj)=="failed"
print("CLI, MCP and event mapping checks passed")
