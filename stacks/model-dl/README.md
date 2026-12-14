# model-dl (tasmania)

Downloads Hugging Face models at a pinned revision to `/srv/backup/model-dl/<job>/model` (3 TB free on the backup
volume), checks every LFS file against the Hub's sha256, and leaves them for the thumb drive (no network model copies
between hosts). One job file per model in `jobs/`.

    ./apply.sh model-dl tasmania
    sudo systemctl start --no-block homelab-model-dl@ds41-flash-1214.service
    sudo journalctl -u homelab-model-dl@ds41-flash-1214.service -o cat   # last line: OK or FAILED

Restarting the unit resumes partial files (curl -C -).
