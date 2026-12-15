machine.wait_for_unit("multi-user.target")
machine.succeed("echo -n password | cryptsetup luksFormat -q --iter-time=1 /dev/vdb -")
machine.succeed("echo -n password | cryptsetup luksOpen -q /dev/vdb cryptroot")
machine.succeed("mkfs.btrfs /dev/mapper/cryptroot")
machine.succeed("PASSWORD=password SYSTEMD_LOG_LEVEL=debug systemd-cryptenroll --tpm2-pcrs=0+2+4+7 --tpm2-device=auto /dev/vdb |& systemd-cat")

bootEntry = machine.succeed("bootctl list --json=short | jq -r '.[0].title'")
if bootEntry == "NixOS (boot-luks)\n":
    machine.succeed("bootctl set-default $(bootctl list --json=short | jq -r '.[0].id')")
else:
    machine.succeed("bootctl set-default $(bootctl list --json=short | jq -r '.[1].id')")

machine.succeed("sync")
machine.crash()
machine.wait_for_unit("multi-user.target")
assert "/dev/mapper/cryptroot on / type btrfs" in machine.succeed("mount")
