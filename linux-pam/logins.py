# Used by test-logins.sh, inside the private copy of the system
import os, pty, re, select, signal, subprocess, sys, time

bad = 0
def check(what, ok, out=""):
    global bad
    print(("  ok      " if ok else "  FAILED  ") + what, flush=True)
    if not ok:
        bad += 1
        print("          " + repr(out[-600:]))

def term(cmd, steps, uid=0, limit=25):
    """Run cmd on a new terminal, answering prompts. Returns (output, status)."""
    pid, fd = pty.fork()
    if pid == 0:
        if uid:
            os.setgroups([97] if uid == 1000 else []); os.setgid(uid); os.setuid(uid)
            os.environ.update(HOME="/home/tester" if uid == 1000 else "/home/guest",
                              USER="tester" if uid == 1000 else "guest")
        os.chdir("/")
        os.execvp(cmd[0], cmd)
    out, pos, steps, end = "", 0, list(steps), time.time() + limit
    while time.time() < end:
        if select.select([fd], [], [], 0.2)[0]:
            try: data = os.read(fd, 4096)
            except OSError: break
            if not data: break
            out += data.decode(errors="replace")
        if steps and (m := re.search(steps[0][0], out[pos:])):
            pos += m.end()
            time.sleep(0.3)
            os.write(fd, (steps.pop(0)[1] + "\n").encode())
    else:
        os.kill(pid, signal.SIGKILL); out += "[timed out]"
    status = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
    os.close(fd)
    return out, status

def run(*cmd, **kw):
    r = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=40, **kw)
    return r.stdout, r.returncode

PW = {"root": "Root-pass-1", "tester": "Test-pass-1", "guest": "Guest-pass-1"}
for user, pw in PW.items():
    out, rc = run("chpasswd", input=f"{user}:{pw}\n")
    check(f"root sets a password for {user}", rc == 0, out)
hashes = [l.split(":")[1] for l in open("/etc/shadow") if l.split(":")[0] in PW]
check("the passwords use yescrypt", all(h.startswith("$y$") for h in hashes), str(hashes))

SHELL = r"[$#] $"
def login(user, pw):
    return term(["login", user], [("assword:", pw), (SHELL, "echo I-am-$(id -un)-$(umask)"), (r"I-am-\w+-\d+", "exit")], limit=10)
for user in "root", "tester":
    out, rc = login(user, PW[user])
    check(f"console login as {user}", f"I-am-{user}-0022" in out, out)
out, rc = login("tester", "wrong")
check("console login refused with a wrong password", "incorrect" in out and "I-am-" not in out, out)

out, rc = term(["su", "-c", "id -u", "tester"], [])
check("su from root needs no password", rc == 0 and "1000" in out and "assword" not in out, out)
out, rc = term(["su", "-", "-c", "echo uid=$(id -u)"], [("assword:", PW["root"])], uid=1000)
check("su to root with the right password", "uid=0" in out, out)
out, rc = term(["su", "-", "-c", "echo uid=$(id -u)"], [("assword:", "wrong")], uid=1000)
check("su to root refused with a wrong password", rc != 0 and "uid=0" not in out, out)

out, rc = term(["sudo", "id", "-u"], [("assword for tester", PW["tester"])], uid=1000)
check("sudo for a wheel member", rc == 0 and re.search(r"^0\r?$", out, re.M), out)
out, rc = term(["sudo", "-k", "id", "-u"], [("assword for tester", "wrong")] * 3, uid=1000)
check("sudo refused with a wrong password", rc != 0 and not re.search(r"^0\r?$", out, re.M), out)
out, rc = term(["sudo", "id", "-u"], [("assword for guest", PW["guest"])], uid=1001)
check("sudo refused for someone outside wheel", rc != 0 and not re.search(r"^0\r?$", out, re.M), out)

NEW = "Another-pass-22"
out, rc = term(["passwd"], [("[Cc]urrent password:", PW["tester"]), ("[Nn]ew password:", NEW), ("[Nn]ew password:", NEW)], uid=1000)
check("a user changes their own password", rc == 0, out)
out, rc = login("tester", NEW)
check("the new password works", "I-am-tester" in out, out)
out, rc = login("tester", PW["tester"])
check("the old password does not", "I-am-" not in out, out)
PW["tester"] = NEW

for cmd in (["useradd", "-m", "extra"], ["chage", "-M", "90", "extra"], ["usermod", "-aG", "wheel", "extra"],
            ["groupadd", "things"], ["chsh", "-s", "/bin/sh", "extra"], ["groupdel", "things"], ["userdel", "-r", "extra"]):
    out, rc = run(*cmd)
    check(" ".join(cmd), rc == 0, out)

open("/run/nologin", "w").write("System is going down\n")
out, rc = login("tester", PW["tester"])
check("users are refused while the system is shutting down", "I-am-" not in out, out)
out, rc = login("root", PW["root"])
check("root is still let in then", "I-am-root" in out, out)
os.unlink("/run/nologin")

run("ssh-keygen", "-A")
run("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", "/tmp/key")
os.rename("/tmp/key.pub", "/home/tester/.ssh/authorized_keys")
os.chown("/home/tester/.ssh/authorized_keys", 1000, 1000)
out, rc = run("/usr/sbin/sshd", "-t")
check("sshd accepts your settings with UsePAM", rc == 0 and not out, out)
log = open("/tmp/sshd.log", "w")
sshd = subprocess.Popen(["/usr/sbin/sshd", "-D", "-e", "-p", "22044", "-o", "ListenAddress=127.0.0.1"], stderr=log)
time.sleep(1)
def ssh(user, *opts, pw=None):
    env = dict(os.environ)
    if pw:
        open("/tmp/ask", "w").write(f"#!/bin/sh\necho '{pw}'\n"); os.chmod("/tmp/ask", 0o755)
        env.update(SSH_ASKPASS="/tmp/ask", SSH_ASKPASS_REQUIRE="force")
    return run("ssh", "-F", "/dev/null", "-p", "22044", "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null",
               "-o", "LogLevel=ERROR", "-o", "NumberOfPasswordPrompts=1", *opts, f"{user}@127.0.0.1", "echo I-am-$(id -un)", env=env, stdin=subprocess.DEVNULL)
KEY = ["-i", "/tmp/key", "-o", "BatchMode=yes"]
def sshlog(): return open("/tmp/sshd.log").read()
out, rc = ssh("tester", *KEY)
check("SSH login with a key", "I-am-tester" in out, out + sshlog())
for how in "keyboard-interactive", "password":
    P = ["-o", "PreferredAuthentications=" + how, "-o", "PubkeyAuthentication=no"]
    out, rc = ssh("tester", *P, pw=PW["tester"])
    check(f"SSH login with a password ({how})", "I-am-tester" in out, out + sshlog())
    out, rc = ssh("tester", *P, pw="wrong")
    check(f"SSH refused with a wrong password ({how})", rc != 0 and "I-am-" not in out, out)
out, rc = ssh("root", "-o", "PreferredAuthentications=password,keyboard-interactive", pw=PW["root"])
check("SSH refuses root with a password", "I-am-" not in out, out)
sshd.terminate()
if os.environ.get("KEEP_LOG"): print(sshlog())

print(f"\n{bad} FAILED: do not install" if bad else "\nAll login tests passed", flush=True)
sys.exit(1 if bad else 0)
