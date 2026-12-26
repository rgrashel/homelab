# model-dl (tasmania, greenland, australia)

Downloads Hugging Face models at a pinned revision to `/srv/backup/model-dl/<job>/model` (3 TB free on the backup
volume), checks every LFS file against the Hub's sha256, and leaves them for the thumb drive (no network model copies
between hosts). One job file per model in `jobs/`.

greenland can also download straight from the Hub onto `/data/model-dl/<job>/model` (`env/greenland.env` sets DL_ROOT;
Rick 2026-12-15, the diffbot 1214 pack); start the same unit there, and no drive step follows.

australia does the same onto `/srv/vm-images/model-dl/<job>/model` (`env/australia.env`; Rick 2026-12-21, the Flare package).

    ./apply.sh model-dl tasmania
    sudo systemctl start --no-block homelab-model-dl@ds41-flash-1214.service
    sudo journalctl -u homelab-model-dl@ds41-flash-1214.service -o cat   # last line: OK or FAILED

Restarting the unit resumes partial files (curl -C -).

## Direct USB downloads on Tasmania

Jobs in `jobs/usb/` run under the transfer unit. Use the job name without the directory or extension.
For example, as lab-lead on Tasmania after applying this stack, run

    sudo systemctl start --no-block homelab-model-xfer@ling-3.3-flash-dc830a5.service

The unit mounts `modelxfer` and streams from the pinned Hub revision to
`/mnt/modelxfer/<job>/model`. Rerunning the same unit resumes unfinished `.part` files on USB.
It saves the publisher's `sha256.txt` entries from Hub metadata for the receiving server.
The drive is flushed and unmounted without reading back the weights. Confirm successful exit
and unmount before unplugging. The receiving server checks its local copy after import.

## Copy a locally verified download

To see what the drive holds (read-only): `sudo systemctl start homelab-model-xfer-list.service` then its journal.

Then copy it to the transfer drive (label `modelxfer`; the unit mounts it at /mnt/modelxfer and unmounts it when done, so
the drive can be unplugged once the unit is inactive). The copy leaves verification to the
receiving host. Without room it lists the drive and fails.

    sudo systemctl start --no-block homelab-model-xfer@ds41-flash-1214.service
    sudo journalctl -u homelab-model-xfer@ds41-flash-1214.service -o cat  # last line: OK or FAILED
