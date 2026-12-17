"""Choose a bootable iPhone from the newest installed iOS runtime."""
import json
import sys

devices = json.load(sys.stdin)["devices"]
for runtime in sorted(devices, reverse=True):
    if ".iOS-" in runtime:
        for device in devices[runtime]:
            if device["name"].startswith("iPhone") and device.get("isAvailable"):
                print(device["udid"])
                sys.exit(0)
sys.exit("No available iPhone simulator")
