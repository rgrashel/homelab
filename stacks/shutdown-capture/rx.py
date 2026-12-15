#!/usr/bin/env python3
# Receives netconsole (kernel log over UDP) from the GPU hosts and appends each line, stamped with UTC time and the sender's
# address, to LOGDIR/<sender>.log. Used to see the last messages of a shutdown, after journald has stopped writing.
import os, socket, sys, time
logdir = sys.argv[1]; port = int(sys.argv[2]) if len(sys.argv) > 2 else 6666
os.makedirs(logdir, exist_ok=True)
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("0.0.0.0", port))
while True:
    data, (ip, _) = s.recvfrom(65535)
    stamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    with open(os.path.join(logdir, ip + ".log"), "a") as f:
        for line in data.decode("utf-8", "replace").splitlines():
            f.write(f"{stamp} {line}\n")
