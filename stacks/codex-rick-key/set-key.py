# Run as root by homelab-codex-rick-key.service: argv = key file, rick's litellm.key, rick's config.toml.
# Replaces the OLD key (the one in rick's litellm.key) wherever config.toml has it, and only there; keeps owner rick and
# mode 600. Prints counts, never a key.
import os, re, sys, pwd
src, kf, cfg = sys.argv[1:]
key = open(src).read().strip(); pw = pwd.getpwnam('rick')
assert key.startswith('sk-') and re.fullmatch(r'[A-Za-z0-9_-]+', key)
def put(path, text):
    tmp = path + '.homelab-tmp'
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, 'w') as f: f.write(text)
    os.chown(tmp, pw.pw_uid, pw.pw_gid); os.chmod(tmp, 0o600); os.replace(tmp, path)
old = open(kf).read().strip() if os.path.exists(kf) else ''
s = open(cfg).read()
n = s.count(old) if old.startswith('sk-') and old != key else 0
new = s.replace(old, key) if n else s
put(kf, key + '\n')
if new != s: put(cfg, new)
print(f"codex-rick-key: litellm.key written; config.toml old key replaced in {n} place(s)")
