machine.wait_for_unit("multi-user.target")
machine.succeed("echo -n password | cryptsetup luksFormat -q --iter-time=1 /dev/vdb -")

bootEntry = machine.succeed("bootctl list --json=short | jq -r '.[0].title'")
if bootEntry == "NixOS (boot-luks)\n":
    machine.succeed("bootctl set-default $(bootctl list --json=short | jq -r '.[0].id')")
else:
    machine.succeed("bootctl set-default $(bootctl list --json=short | jq -r '.[1].id')")

machine.succeed("sync")
machine.crash()
machine.wait_for_unit("multi-user.target")
