"""Run native fixtures on a newly created, disposable iOS simulator."""

import json
import subprocess


def _simctl(*args: str, timeout: int = 60) -> str:
    return subprocess.check_output(
        ["xcrun", "simctl", *args], text=True, timeout=timeout
    ).strip()


def _main() -> None:
    devices = json.loads(_simctl("list", "devices", "available", "-j"))["devices"]
    # Reuse the runner's installed device type and runtime, never its data.
    runtime, model = next(
        (runtime, device["deviceTypeIdentifier"])
        for runtime, models in devices.items()
        if ".iOS-" in runtime
        for device in models
        if device["name"].startswith("iPhone")
    )
    for attempt in range(2):
        device = _simctl("create", "UCloud fixtures", model, runtime)
        try:
            print(f"Booting fresh {model} on {runtime}", flush=True)
            try:
                subprocess.run(
                    ["xcrun", "simctl", "bootstatus", device, "-b"],
                    check=True, timeout=240,
                )
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                if attempt:
                    raise
                print("Simulator startup failed. Retrying with a new device.", flush=True)
                continue
            subprocess.run(
                ["flutter", "test", "-d", device,
                 "--dart-define=UCLOUD_DISPOSABLE_DEVICE=true",
                 "integration_test/platform_test.dart", "-r", "expanded"],
                check=True, timeout=900,
            )
            return
        finally:
            subprocess.run(["xcrun", "simctl", "shutdown", device], check=False, timeout=60)
            _simctl("delete", device)


if __name__ == "__main__":
    _main()
