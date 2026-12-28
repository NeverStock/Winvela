"""Run with a fresh preview build and the loopback sample server."""
import base64
import contextlib
import hashlib
import json
import os
from pathlib import Path
import select
import subprocess
import tempfile
import time

root = Path(__file__).resolve().parents[1]
build = root / ".build"
test = build / "test"
preview = build / "winvela-preview"
env = dict(os.environ, WINVELA_TEST_LOCALES=str(root/"mac/Locales"), WINVELA_ONLY_MCP="1",
           DYLD_LIBRARY_PATH=str(build/"prefix/lib"))
env["TEST_CERT"] = hashlib.sha256(subprocess.check_output(
    ["openssl", "x509", "-in", test/"cert.pem", "-outform", "DER"])).hexdigest()

@contextlib.contextmanager
def process(cmd, **opts):
    p = subprocess.Popen(cmd, cwd=test, env=env, **opts)
    try:
        yield p
    finally:
        if p.poll() is None:
            p.terminate()
            p.wait(timeout=5)

class Client:
    def __init__(self, child):
        self.proc=child
        self.seq=0
        result=self.request("initialize",protocolVersion="2025-11-25",capabilities={},
                            clientInfo={"name":"Test Agent","version":"1"})["result"]
        assert result["protocolVersion"]=="2025-11-25"
        self.send({"jsonrpc":"2.0","method":"notifications/initialized"})

    def send(self, body):
        self.proc.stdin.write(json.dumps(body).encode()+b"\n")
        self.proc.stdin.flush()

    def read(self):
        assert select.select([self.proc.stdout],[],[],8)[0], "MCP timeout"
        return json.loads(self.proc.stdout.readline())

    def request(self,method,**params):
        self.seq+=1
        self.send({"jsonrpc":"2.0","method":method,"id":self.seq,"params":params})
        result=self.read()
        assert result["id"]==self.seq
        return result

    def call(self,tool,fail=False,**args):
        result=self.request("tools/call",name="winvela_"+tool,arguments=args)["result"]
        assert result["isError"]==fail, (tool, str(result)[:240])
        if fail:
            return result["content"][0]["text"]
        if tool=="screenshot":
            image=result["content"][1]
            assert image["mimeType"]=="image/jpeg" and base64.b64decode(image["data"]).startswith(b"\xff\xd8")
        return result["structuredContent"]

def exercise(base, app):
    def wait(name):
        for _ in range(200):
            if (base/name).exists():
                return
            assert app.poll() is None, "Preview quit"
            time.sleep(0.08)
        raise AssertionError("Waiting for "+name)

    def agent():
        return process([preview,"--mcp"],stdin=subprocess.PIPE,stdout=subprocess.PIPE)

    wait("ready")
    with agent() as p:
        c=Client(p)
        listing=c.request("tools/list")["result"]["tools"]
        assert len(listing)==14
        assert c.request("tools/call",name="raw",arguments={})["error"]["code"]==-32602
        c.call("request_connection",True,profileId="no",host="127.0.0.1")
        c.send({"jsonrpc":"2.0","method":"tools/call","id":"cancel",
                "params":{"name":"winvela_list_connections","arguments":{}}})
        c.send({"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":"cancel"}})
        time.sleep(0.5)
        assert "Declined" in c.call("list_connections",True)
        (base/"accept").touch()
        wait("allowed")
        profiles=c.call("list_connections")["profiles"]
        assert len(profiles)==1 and set(profiles[0])=={"label","profileId","protocol"}
        assert profiles[0]["label"]=="Studio"
        rows=c.call("list_sessions")["sessions"]
        assert len(rows)==1 and rows[0]["profileId"]==profiles[0]["profileId"]
        assert not any(s in str(rows) for s in ["Private","127.0.0.1","unit","sample"])
        sid=rows[0]["sessionId"]
        stats=c.call("session_stats",sessionId=sid)
        assert stats["width"]==1280 and stats["height"]==800 and not stats["controlled"]
        c.call("screenshot",True,sessionId=sid)
        c.call("type_text",True,sessionId=sid,text="x")
        assert c.call("request_control",sessionId=sid)["controlled"]
        with agent() as p2:
            other=Client(p2)
            other.call("list_sessions")
            other.call("screenshot",True,sessionId=sid)
            other.call("release_control",True,sessionId=sid)
        shot=c.call("screenshot",sessionId=sid)
        frame=c.call("screenshot",sessionId=sid)["frameId"]
        c.call("mouse",True,sessionId=sid,action="click",frameId=shot["frameId"],x=5,y=10)
        c.call("mouse",True,sessionId=sid,action="click",frameId=frame,x=1280,y=0)
        c.call("mouse",sessionId=sid,action="click",frameId=frame,x=234,y=125)
        c.call("mouse",sessionId=sid,action="drag",frameId=frame,x=200,y=120,toX=222,toY=123)
        c.call("key",sessionId=sid,key="ctrl+a")
        c.call("type_text",sessionId=sid,text="а")
        c.call("type_text",True,sessionId=sid,text="a\n")
        (base/"controlled").touch()
        wait("stopped")
        c.call("screenshot",True,sessionId=sid)
        c.call("request_control",sessionId=sid)
        assert c.call("release_control",sessionId=sid)["released"]
        c.call("request_control",sessionId=sid)
        p.stdin.close()
        assert p.wait(timeout=3)==0
    (base/"disconnected").touch()
    wait("vnc")
    with agent() as p:
        c=Client(p)
        vnc=next(x for x in c.call("list_sessions")["sessions"] if x["protocol"]=="VNC")
        sid=vnc["sessionId"]
        assert c.call("request_control",sessionId=sid)["controlled"]
        shot=c.call("screenshot",sessionId=sid)
        assert (shot["width"],shot["height"])==(960,600)
        c.call("mouse",sessionId=sid,frameId=shot["frameId"],action="right",x=5,y=3)
        c.call("type_text",sessionId=sid,text="x")
        (base/"vncDone").touch()
    if "WINVELA_TEST_SSH_PORT" in env:
        wait("ssh")
        with agent() as p:
            c=Client(p)
            profiles=c.call("list_connections")["profiles"]
            for proto in ("SSH","SFTP"):
                profile=next(x for x in profiles if x["protocol"]==proto)
                sid=c.call("request_connection",profileId=profile["profileId"])["sessionId"]
                for _ in range(100):
                    stats=c.call("session_stats",sessionId=sid)
                    if stats["state"]=="active":
                        break
                    time.sleep(0.05)
                assert stats["state"]=="active"
                c.call("request_control",sessionId=sid)
                c.call("screenshot",True,sessionId=sid)
                if proto=="SSH":
                    c.call("type_text",sessionId=sid,text="sample echo")
                    c.call("key",sessionId=sid,key="enter")
                    for _ in range(50):
                        rows=c.call("terminal",sessionId=sid)["rows"]
                        if "sample echo" in str(rows):
                            break
                        time.sleep(0.05)
                    assert "sample echo" in str(rows)
                else:
                    for _ in range(50):
                        listing=c.call("sftp_list",sessionId=sid)
                        if listing["state"]=="idle":
                            break
                        time.sleep(0.05)
                    assert "hello.txt" in str(listing)
                    c.call("sftp_transfer",True,sessionId=sid,direction="upload",path="invalid")
                    c.call("sftp_transfer",True,sessionId=sid,direction="download",name="../hello.txt")
                    c.call("sftp_open",sessionId=sid,path="folder")
                    for _ in range(50):
                        listing=c.call("sftp_list",sessionId=sid)
                        if listing["path"]=="/folder":
                            break
                        time.sleep(0.05)
                    assert listing["path"]=="/folder"
                    result=c.call("sftp_transfer",sessionId=sid,direction="upload")
                    assert result["waitingForLocalSelection"]
                    time.sleep(0.3)
                c.call("release_control",sessionId=sid)
                print("OK MCP approved connection, inspection and interaction",proto)
        (base/"sshDone").touch()
    if "WINVELA_RA_PREVIEW_PIN" in env:
        wait("assistance")
        with agent() as p:
            c=Client(p)
            row=next(x for x in c.call("list_sessions")["sessions"] if x["protocol"]=="MSRA")
            assert row["state"]=="viewOnly"
            sid=row["sessionId"]
            c.call("request_control",True,sessionId=sid)
            c.call("screenshot",True,sessionId=sid)
            (base/"viewOnly").touch()
            wait("interact")
            c.call("request_control",sessionId=sid)
            shot=c.call("screenshot",sessionId=sid)
            c.call("mouse",sessionId=sid,frameId=shot["frameId"],x=640,y=400,action="click")
            c.call("key",sessionId=sid,key="a")
            c.call("type_text",sessionId=sid,text="а")
            time.sleep(0.15)
            (base/"interacted").touch()
            wait("revoked")
            c.call("key",True,sessionId=sid,key="a")
            c.call("screenshot",True,sessionId=sid)
            (base/"msraDone").touch()
    wait("disabled")
    with agent() as p:
        assert "enable MCP" in Client(p).call("list_sessions",True)
    (base/"done").touch()
    assert app.wait(timeout=8)==0

with tempfile.TemporaryDirectory(dir=build/"tmp") as tmp:
    env["HOME"]=env["WINVELA_PREVIEW_HOME"]=tmp
    with (Path(tmp)/"peer.log").open("wb") as log, process(
            [build/"rdp/server/Sample/sfreerdp-server","--port=33967","--cert=cert.pem","--key=key.pem"],
            stdout=log,stderr=log) as peer:
        time.sleep(0.5)
        assert peer.poll() is None
        port=Path(tmp)/"vnc.port"
        with process(["python3",root/"scripts/vnc-preview.py",port]) as vnc:
            for _ in range(100):
                if port.exists():
                    break
                time.sleep(0.03)
            env["WINVELA_TEST_VNC_PORT"]=port.read_text()
            with process([preview]) as app:
                exercise(Path(tmp),app)
            assert vnc.wait(timeout=5)==0
        report=(Path(tmp)/"peer.log").read_text(errors="replace")
        assert all("verified "+kind in report for kind in ("keyboard","mouse","unicode_keyboard"))
print("OK MCP stdio, dual client isolation, profile filtering, consent, frames, mouse, keys, Unicode, stop, exit and disable")
