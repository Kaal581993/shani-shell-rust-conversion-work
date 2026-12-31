"""The hardware list: each device, its driver, and the ones that need one."""

import importlib.util
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("sm", ROOT / "bridge/system_machine.py")
sm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sm)

LSPCI = """Slot:\t0000:00:00.0
Class:\tHost bridge
Vendor:\tIntel Corporation
Device:\tHost Bridge
Module:\tigen6_edac

Slot:\t0000:00:02.0
Class:\tVGA compatible controller
Vendor:\tIntel Corporation
Device:\tIris Xe Graphics
Driver:\ti915
Module:\ti915
Module:\txe

Slot:\t0000:03:00.0
Class:\tNetwork controller
Vendor:\tBroadcom Inc.
Device:\tBCM4352
Module:\twl
"""


def usb(tmp_path, name, dev, interfaces):
    d = tmp_path / name
    d.mkdir(parents=True)
    for k, v in dev.items():
        (d / k).write_text(v + "\n")
    for i, (cls, driver) in enumerate(interfaces):
        n = d / f"{name}:1.{i}"
        n.mkdir()
        (n / "bInterfaceClass").write_text(cls + "\n")
        if driver:
            os.symlink(f"/sys/bus/usb/drivers/{driver}", n / "driver")


def test_a_wifi_card_without_a_driver_comes_first(tmp_path, monkeypatch):
    usb(tmp_path, "1-1", {"idVendor": "04f2", "product": "Integrated Camera", "bDeviceClass": "ef"}, [("0e", "uvcvideo"), ("0e", "uvcvideo")])
    usb(tmp_path, "1-2", {"idVendor": "06cb", "idProduct": "00fc", "bDeviceClass": "ff"}, [("ff", "")])
    usb(tmp_path, "usb1", {"idVendor": "1d6b", "product": "xHCI Host Controller", "bDeviceClass": "09"}, [("09", "hub")])
    monkeypatch.setattr(sm, "USB_DIR", str(tmp_path))
    monkeypatch.setattr(sm, "USB_IDS", "/nonexistent")
    monkeypatch.setattr(sm, "_have", lambda c: True)
    monkeypatch.setattr(sm, "_run", lambda *a: type("R", (), {"stdout": LSPCI})())
    got = sm.devices()
    first, second = got["devices"][:2]
    assert got["missing"] == 1 and first["name"] == "BCM4352" and first["modules"] == ["wl"]
    assert second["driver"] == "i915" and second["modules"] == ["i915", "xe"]
    rows = {d["name"]: d for d in got["devices"]}
    assert rows["Integrated Camera"]["driver"] == "uvcvideo" and rows["Integrated Camera"]["kind"] == "camera"
    assert not rows["USB 06cb:00fc"]["missing"] and not rows["Host Bridge"]["missing"]
    assert "xHCI Host Controller" not in rows


def test_no_lspci_still_lists_usb(tmp_path, monkeypatch):
    usb(tmp_path, "1-1", {"idVendor": "1", "product": "Keys", "bDeviceClass": "00"}, [("03", "usbhid")])
    monkeypatch.setattr(sm, "USB_DIR", str(tmp_path))
    monkeypatch.setattr(sm, "USB_IDS", "/nonexistent")
    monkeypatch.setattr(sm, "_have", lambda c: False)
    got = sm.devices()
    assert got["have"] == {"lspci": False} and [d["kind"] for d in got["devices"]] == ["input"]


def test_a_device_that_does_not_name_itself_is_looked_up(tmp_path, monkeypatch):
    ids = tmp_path / "usb.ids"
    ids.write_text("# list\n1234  Other\n\t0026  Wrong one\n8087  Intel Corp.\n\t0026  AX201 Bluetooth\nC 00  (Defined)\n\t0026  Not this\n")
    usb(tmp_path / "d", "1-1", {"idVendor": "8087", "idProduct": "0026", "bDeviceClass": "e0"}, [("e0", "btusb")])
    monkeypatch.setattr(sm, "USB_DIR", str(tmp_path / "d"))
    monkeypatch.setattr(sm, "USB_IDS", str(ids))
    monkeypatch.setattr(sm, "_have", lambda c: False)
    got = sm.devices()["devices"][0]
    assert (got["maker"], got["name"]) == ("Intel Corp.", "AX201 Bluetooth")
