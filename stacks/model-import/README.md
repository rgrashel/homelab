# model-import (greenland, australia)

The far side of stacks/model-dl: model files reach the GPU hosts by thumb drive only (no network model copies). With the
transfer drive (label `modelxfer`) plugged in:

    sudo systemctl start --no-block homelab-model-import@ds41-flash-1214.service
    sudo journalctl -u homelab-model-import@ds41-flash-1214.service -u homelab-model-verify@ds41-flash-1214.service -o cat

The import mounts the drive read-only, copies `jobs/<job>.env`'s SRC folder to MODEL_ROOT/DEST, and unmounts the drive
(unplug it once the import unit is inactive). On success homelab-model-verify@<job> checks every LFS file against the
Hub's sha256 (last line OK or FAILED). Restarting an import resumes (rsync).

Per-host settings go in env/<host>.env (australia: MODEL_ROOT=/srv/vm-images/models); they override the job's MODEL_ROOT.
