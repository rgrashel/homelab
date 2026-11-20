#!/usr/bin/env bash
# Runs ON australia (apply.sh): Rick's own development VM `rick-dev` (Rick 2026-11-20, terminal: "Yep, go ahead." to
# "a dedicated dev VM on australia, separate from australia-dev": 16 vCPU, 32 GB, 150 GB). KVM/libvirt like australia-dev
# (~/devvm), on the same libvirt NAT network (virbr0) at 192.168.122.11, its own tailnet machine.
# Kept out on purpose: no homelab age key, no loop GitHub App keys or LiteLLM role keys, no key back into australia.
# In it: SSH keys of Rick's laptop (cayman), this host's build key and the homelab deploy key (tasmania applies the
# codex-cli and dsh-cli stacks to it). Creates the VM once; every apply re-runs vm/provision.sh (idempotent).
# Rick signs in himself, once: Tailscale (the link below), `gh auth login`, `codex login --device-auth`.
set -euo pipefail
cd "$(dirname "$0")"
NAME=rick-dev; MAC=52:54:00:a5:de:02; IP=192.168.122.11; VCPUS=16; MEM_MIB=32768; DISK_GB=150
IMG=~/devvm/resolute-server-cloudimg-amd64.img                                    # Ubuntu 26.04 cloud image, as australia-dev
IMG_SHA=8800651811af9a85465ad1d552add729947bb16488dddb4a9b5305a3d97332b2           # from ~/devvm/SHA256SUMS (cloud-images.ubuntu.com)
DISK=/var/lib/libvirt/images/$NAME.qcow2
KEY=~/.ssh/id_ed25519_rickdev
SSH=(ssh -i "$KEY" -o UserKnownHostsFile="$HOME/.ssh/known_hosts_rickdev" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=5 -o BatchMode=yes "rick@$IP")

if ! sudo virsh dominfo $NAME >/dev/null 2>&1; then
  echo "$IMG_SHA  $IMG" | sha256sum -c --quiet
  [ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N "" -C australia-to-rick-dev -f "$KEY"
  rick_key=$(grep -m1 ' cayman$' ~/.ssh/authorized_keys)
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  sed -e "s|@RICK_KEY@|$rick_key|" -e "s|@BUILD_KEY@|$(cat "$KEY.pub")|" -e "s|@DEPLOY_KEY@|$(cat vm/deploy-key.pub)|" \
    vm/user-data.tmpl > "$t/user-data"
  printf 'instance-id: %s-1\nlocal-hostname: %s\n' $NAME $NAME > "$t/meta-data"
  sudo virsh net-update default add ip-dhcp-host "<host mac='$MAC' name='$NAME' ip='$IP'/>" --live --config >/dev/null 2>&1 || true
  sudo qemu-img convert -O qcow2 "$IMG" "$DISK"
  sudo qemu-img resize "$DISK" ${DISK_GB}G >/dev/null
  OS=$(osinfo-query os 2>/dev/null | grep -o 'ubuntu26\.04' | head -1 || true); OS=${OS:-ubuntu24.04}
  sudo virt-install --name $NAME --memory $MEM_MIB --vcpus $VCPUS --cpu host-passthrough --osinfo "$OS" \
    --disk path="$DISK",format=qcow2,bus=virtio,discard=unmap --import \
    --network network=default,model=virtio,mac=$MAC \
    --cloud-init user-data="$t/user-data",meta-data="$t/meta-data" \
    --graphics none --console pty,target_type=serial --noautoconsole --autostart 2>&1 | tail -2
  ssh-keygen -f "$HOME/.ssh/known_hosts_rickdev" -R $IP >/dev/null 2>&1 || true
  echo "rick-dev: created; waiting for first boot"
fi
# australia-dev's gotcha: after a cloud-init import the first guest reboot can leave the domain shut off.
sudo virsh domstate $NAME | grep -q running || sudo virsh start $NAME >/dev/null
for i in $(seq 1 90); do "${SSH[@]}" true 2>/dev/null && break; sleep 4; done
"${SSH[@]}" true || { echo "rick-dev: no SSH answer"; exit 1; }
echo "rick-dev: first-boot setup: $("${SSH[@]}" 'cloud-init status --wait' 2>&1 | tail -1)"
scp -q -i "$KEY" -o UserKnownHostsFile="$HOME/.ssh/known_hosts_rickdev" vm/provision.sh "rick@$IP:/tmp/rick-dev-provision.sh"
"${SSH[@]}" 'sudo bash /tmp/rick-dev-provision.sh && rm -f /tmp/rick-dev-provision.sh'
st=$("${SSH[@]}" 'tailscale status --json 2>/dev/null | jq -r .BackendState' || true)
if [ "$st" = Running ]; then echo "rick-dev: tailnet $("${SSH[@]}" 'tailscale ip -4')"
else echo "rick-dev: NOT on the tailnet yet ($st). Rick signs in: ssh australia, then ssh -i $KEY rick@$IP sudo tailscale up --hostname=$NAME"; fi
sudo virsh dominfo $NAME | grep -E 'State|CPU\(s\)|Max memory|Autostart'
