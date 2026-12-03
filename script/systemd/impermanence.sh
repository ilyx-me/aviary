#!/bin/sh

mapper_device=$1

delete_subvolume_recursively() {
    IFS=$'\n'
    for i in $(btrfs subvolume list -o "$1" | cut -f 9- -d ' '); do
        delete_subvolume_recursively "/btrfs_tmp/$i"
    done
    btrfs subvolume delete "$1"
}

mkdir /btrfs_tmp
mkdir -p /btrfs_tmp/old_roots
mount /dev/mapper/"$mapper_device" /btrfs_tmp

# Ensure persist subvolue exists
# Mostly needed for runNixOSTests using BTRFS
if [[ ! -e /btrfs_tmp/persist ]]; then
    btrfs subvolume create /btrfs_tmp/persist
fi

# Keep the last 7 subvolumes and delete any older than 14 days
if [ "$(find /btrfs_tmp/old_roots -mindepth 1 -maxdepth 1 -type d | wc -l)" -gt 7 ]; then
    for i in $(find /btrfs_tmp/old_roots/ -maxdepth 1 -mtime +14); do
        delete_subvolume_recursively "$i"
    done
fi

# Archive last root subvolume and create fresh root subvolume
if [[ -e /btrfs_tmp/root ]]; then
    timestamp=$(date --date="@$(stat -c %Y /btrfs_tmp/root)" "+%Y-%m-%-d_%H:%M:%S")
    mv /btrfs_tmp/root "/btrfs_tmp/old_roots/$timestamp"
fi
btrfs subvolume create /btrfs_tmp/root

# Hand off recovery wifi credentials
if [[ -e "/btrfs_tmp/persist/wpa_supplicant-wifi0.conf" ]]; then
    rm /btrfs_tmp/persist/wpa_supplicant-wifi0.conf
fi
if [[ -e "/etc/wpa_supplicant/wpa_supplicant-wifi0.conf" ]]; then
    cp /etc/wpa_supplicant/wpa_supplicant-wifi0.conf /btrfs_tmp/persist/wpa_supplicant-wifi0.conf
fi

umount /btrfs_tmp
echo "Impermanence completed successfully!";
