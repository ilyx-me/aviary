machine.wait_for_unit("multi-user.target")
machine.succeed("echo -n password | cryptsetup luksFormat -q --iter-time=1 /dev/vdb -")
machine.succeed("echo -n password | cryptsetup luksOpen -q /dev/vdb cryptroot")
machine.succeed("mkfs.btrfs /dev/mapper/cryptroot")

bootEntry = machine.succeed("bootctl list --json=short | jq -r '.[0].title'")
if bootEntry == "NixOS (boot-luks)\n":
    machine.succeed("bootctl set-default $(bootctl list --json=short | jq -r '.[0].id')")
else:
    machine.succeed("bootctl set-default $(bootctl list --json=short | jq -r '.[1].id')")

machine.succeed("sync")
machine.crash()
machine.start()
machine.wait_for_text("[Pp]assphrase for")
machine.send_key("ctrl-alt-f9")
machine.wait_for_text("sh-")

machine.send_chars("ip route show default\n")
machine.wait_for_text("default via")

machine.send_chars("systemctl status sshd --no-pager\n")
machine.wait_for_text("active")

machine.send_chars("printf '\\033c'\n")
machine.wait_for_text("sh-")

machine.send_chars("tailscale ip\n")
machine.wait_for_text("100.")
