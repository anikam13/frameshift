"""Choose a bootable iPhone from the newest installed iOS runtime."""
import json
import sys

devices = json.load(sys.stdin)["devices"]
runtimes = [key for key in devices if ".iOS-" in key]


def version(runtime):
    return tuple(map(int, runtime.split(".iOS-")[-1].split("-")))


for runtime in sorted(runtimes, key=version, reverse=True):
    for device in devices[runtime]:
        if device["name"].startswith("iPhone") and device.get("isAvailable"):
            print(device["udid"])
            sys.exit(0)
sys.exit("No available iPhone simulator")
