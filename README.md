# hpsa-ses

Drive-bay lights and bay maps for SAS disk shelves attached to an **HP/HPE Smart Array controller in
HBA mode**, without swapping the controller for an LSI/Broadcom HBA.

- `hpsa-ses map`: which disk is in which bay, read from the shelf itself
- `hpsa-ses locate 9 on`: bay 9's identify light (refused for an empty bay; `--force` overrides)
- `hpsa-ses fault 9 on`: steady fault light on bay 9
- `hpsa-ses leds`: lights follow ZFS automatically: failed disk = fault (amber), and on HP ProLiant
  backplanes the **drive-status light in the center of the activity ring turns green for pool members**,
  just as it does for a Smart Array RAID member (HBA mode normally leaves it dark)

## Why

With an LSI HBA, a shelf's SES enclosure device shows up in Linux and `ledctl`, `sg_ses` or ZED's own
LED support just work. Behind a Smart Array in HBA mode they don't: the `hpsa` driver **masks**
enclosure devices, and you'll see this in `dmesg`:

```
hpsa 0000:0d:00.0: scsi 2:0:23:0: masked Enclosure  <VENDOR> <MODEL> enclosure ...
```

There's no `/sys/class/enclosure`, no SES device for `sg_ses`, and `ssacli ... modify led=on` answers
"not supported with the current configuration" in HBA mode. On third-party shelves the controller
can't read bay numbers either (`bay Unknown`, or Bay 255 in the iLO).

## How it works

The controller still forwards commands to hidden devices through its **CISS pass-through ioctl**
(`CCISS_PASSTHRU`), the channel HP's own tools use. `hpsa-ses`:

1. asks the controller for its full device list (CISS *Report Physical LUNs*, extended), which includes the masked enclosure;
2. sends standard **SES** commands to the enclosure through the pass-through:
   - *Receive Diagnostic Results*, pages 1, 2 and 0x0A: configuration, element status, and each bay's attached SAS address, which gives the bay map;
   - *Send Diagnostic*, control page 2, to set or clear a device slot's IDENT/FAULT request bits;
3. matches SAS addresses to serial numbers and Linux devices, and ZFS vdevs to bays (cached, so a dead or pulled disk still gets its bay lit).

Pure Python 3 standard library: no driver changes, no kernel module, no extra packages.

## Requirements

- Linux with the `hpsa` driver and the `sg` module (`modprobe sg`; add `sg` to `/etc/modules-load.d/` to keep it)
- root (the pass-through needs `CAP_SYS_RAWIO`)
- Python 3.8+
- For `leds`: OpenZFS 2.3+ (`zpool status -j`)

## Install

```sh
install -m 0755 hpsa-ses /usr/local/sbin/hpsa-ses
echo sg > /etc/modules-load.d/sg.conf && modprobe sg

hpsa-ses enclosures          # what's behind your Smart Array(s)
hpsa-ses map                 # bay -> disk
hpsa-ses status              # enclosure health + bays with lights on
hpsa-ses locate 0 on         # go look; then: hpsa-ses locate 0 off
```

If more than one non-HP enclosure is attached, pick one with `-e <index or WWID>` (from `hpsa-ses enclosures`).
HP's own backplanes are listed too; they're skipped by default but can be selected with `-e`.

### Lights that follow ZFS

| Disk | Shelf / backplane light |
|---|---|
| Pool member, healthy | HP backplane: center green (SES array slot "OK") |
| Spare, unused, not in a pool | Dark, as HP shows spares and unconfigured drives |
| Failed (FAULTED / UNAVAIL / REMOVED / DEGRADED) | Fault (amber); stays on its bay after the disk is pulled, until ZFS drops it |
| In a raid group that has lost redundancy | Also "do not remove" |
| Spare in use after a failure | Center green |


```sh
install -m 0755 contrib/all-hpsa-ses-leds.sh /etc/zfs/zed.d/
install -m 0644 contrib/hpsa-ses-leds.service contrib/hpsa-ses-leds.timer /etc/systemd/system/
systemctl daemon-reload && systemctl enable --now hpsa-ses-leds.timer && systemctl restart zfs-zed

# test without touching the pool: pretend one disk failed, look, then run again normally to clear it
hpsa-ses leds --pretend-failed wwn-0x5000000000000a4c
hpsa-ses leds
```

The ZED hook runs `hpsa-ses leds` on every disk event; the timer re-checks every 10 minutes in case an event is missed
(and puts the lights back after a reboot: the backplane forgets them). Without `-e`, `leds` covers every enclosure.
It never changes a locate you set by hand.

## Safety

- Reads use *Inquiry*, *Report Physical LUNs* and *Receive Diagnostic Results* only.
- The only write is SES control page 2 with **one** device slot selected, carrying just its IDENT and FAULT request bits. DEVICE OFF, bypass and every other element are always sent as 0 / not selected, so it can't power off or bypass a disk.
- The Smart Array's own built-in SES device (vendor `PMCSIERA`, model `SRCv24x6G`) is skipped entirely. A *Receive
  Diagnostic Results* sent to it locked up a P822 in testing (`Controller lockup detected`, cleared by a reboot), so
  hpsa-ses never sends it anything.
- Test it on an empty bay or an unused disk first.

## Tested with

- HP Smart Array **P822** (firmware 8.32) in HBA mode, `hpsa` driver, Linux 7.0
- NetApp **IOM6** shelf modules (enclosure model `DS424IOM6E`), 24 bays (6 rows of 4, bay 0 top left), with SAS and interposer-equipped SATA disks
- HP ProLiant Gen8 12+2 LFF drive backplane (enclosure model `Gen8 ServBP 12+2`): bay map (`-e <index>`; SES slots 0–11 = front bays 1–12, 12–13 = rear cage), locate, fault, and the drive-status (center) light via the array-slot "OK" request, all confirmed by eye
- OpenZFS 2.4

Other Smart Arrays that support HBA mode (P420, P430, P440, P822, P840…) and other SES shelves
(NetApp IOM3/IOM6/IOM12, HP D2600/D2700, EMC, Supermicro…) should behave the same, but haven't been
tested. Reports welcome.

## Limits

- The bay map relies on the shelf reporting SES page 0x0A (additional element status); most SAS shelves do. Both element-index styles are handled (with and without overall elements, the EIIOE bit), since HP backplanes and NetApp IOMs differ there.
- Element names in `status` are generic: vendor-specific element types show as hex.
- Not affiliated with HP/HPE or NetApp.

## License

MIT, see [LICENSE](LICENSE).
