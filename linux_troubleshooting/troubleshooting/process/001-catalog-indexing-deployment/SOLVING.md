# Troubleshooting Report: Catalog Indexing Worker

## Incident Overview

| Field | Details |
|---|---|
| Environment | Ubuntu Server VM |
| Service | `catalog-indexer.service` |
| Application | Catalog Indexing Worker |
| Main Process | Python 3 |
| PID | `1818` |
| Incident Type | Process |
| Root Cause | Process suspended by `SIGSTOP` |
| Resolution | Resume process using `SIGCONT` |

## 1. Initial Investigation

The first step was understanding what the application actually did.

I inspected the worker's source code:

`/opt/catalog-indexer/worker.py`

Then, I traced the paths referenced by the application to understand its output and state management.

Two important locations were identified:

- `/var/log/catalog-indexer/worker.log`: Application activity log.
- `/var/lib/catalog-indexer/last_progress`: Timestamp of the last completed batch.

After inspecting these files, I found that the worker had only completed its first batch.

The heartbeat timestamp was also no longer being updated.

This indicated that the application had stopped making progress.

## 2. Service Investigation

I checked the service status using:

```bash
systemctl status catalog-indexer
```

The service reported:

```text
Active: active (running)
Main PID: 1818 (python3)
```

Despite the lack of application progress, systemd reported the service as running.

I also inspected the service configuration:

```bash
systemctl cat catalog-indexer.service
```

The service used:

```ini
Restart=on-failure
```

There were no obvious service configuration errors or crash reports.

I initially considered whether systemd was failing to supervise the application correctly.

## 3. Resource Investigation

Next, I inspected the process's cgroup configuration.

I checked:

- `memory.max`
- `memory.high`
- `memory.current`
- `cpu.max`
- `cpu.stat`
- `pids.max`
- `pids.current`

The results showed no apparent CPU or memory restrictions.

The process was not being throttled by its cgroup configuration.

I also inspected the state directory permissions using:

```bash
namei -l /var/lib/catalog-indexer
```

The directory permissions did not indicate an obvious access problem.

## 4. Process Investigation

I used my own process inspection tool, FinSpect, to examine PID 1818.

```bash
sudo finspect 1818
```

The output revealed something important:

```text
PROCESS
  python3 (1818) · stopped · root
```

This was the first clear indication that the process itself was not operating normally.

I then inspected the process using:

```bash
ps aux | grep indexer
```

The output showed:

```text
root  1818  0.0  0.7  20432  12476 ?  Ts  05:47  0:00 python3 /opt/catalog-indexer/worker.py
```

The `T` process state indicated that the process was stopped.

I looked up the meaning of the state and investigated how Linux could resume a stopped process.

## 5. Root Cause Identification

The process had been suspended by `SIGSTOP`.

This explained the symptoms:

- The process still existed.
- Its PID remained unchanged.
- systemd continued reporting the service as active.
- The application did not execute its normal workload.
- No new batches were completed.
- The heartbeat timestamp remained unchanged.

The issue was not caused by resource exhaustion, filesystem permissions, or an application crash.

The process had simply been suspended.

## 6. Recovery

I resumed the process using:

```bash
sudo kill -CONT 1818
```

`SIGCONT` instructs the Linux kernel to resume a process that has been stopped.

After sending the signal, I checked the process state again:

```bash
ps aux | grep indexer
```

The process state changed from:

```text
Ts
```

to:

```text
Ss
```

The process was no longer stopped.

## 7. Post-Recovery Verification

I checked the application log again:

```bash
cat /var/log/catalog-indexer/worker.log
```

New entries appeared:

```text
completed indexing batch 2
completed indexing batch 3
completed indexing batch 4
...
completed indexing batch 12
```

I also checked the heartbeat:

```bash
cat /var/lib/catalog-indexer/last_progress
```

The timestamp had been updated.

This confirmed that the worker had resumed its workload.

## 8. Lessons Learned

This incident taught me several important things about Linux process management.

1. A service reporting `active (running)` does not necessarily mean its application is making progress.
2. Process state is an important part of troubleshooting.
3. `SIGSTOP` suspends a process without terminating it.
4. `SIGCONT` resumes a suspended process.
5. Cgroups are useful for investigating resource restrictions, but not every stalled process is caused by resource limitations.
6. Application logs and heartbeat files are valuable for identifying whether a process is actually doing its job.

### Signal Reference

| Signal | Purpose |
|---|---|
| `SIGSTOP` | Immediately suspend a process. Cannot be caught or ignored. |
| `SIGTSTP` | Request a process to stop. |
| `SIGCONT` | Resume a stopped process. |
| `SIGTERM` | Request graceful process termination. |
| `SIGKILL` | Forcefully terminate a process. |

## 9. Final Conclusion

The `catalog-indexer` service appeared healthy from systemd's perspective, but its worker process had been suspended by `SIGSTOP`.

The issue was resolved by sending `SIGCONT` to the affected PID.

The worker resumed processing batches, and its heartbeat and application logs started updating again.

**Key takeaway:**

> A running service does not necessarily mean a working process. Always investigate the actual process state and verify application progress.

## My TroubleShooting Command Flow
```bash
rikka@Miko-server:~$ systemctl status catalog-indexer
● catalog-indexer.service - Catalog Indexing Worker
     Loaded: loaded (/etc/systemd/system/catalog-indexer.service; enabled; preset: enabled)
     Active: active (running) since Sun 2026-12-20 05:47:23 UTC; 1min 49s ago
 Invocation: 8ca35202efed4e78bc9367e3e903cbb4
   Main PID: 1818 (python3)
      Tasks: 1 (limit: 1889)
     Memory: 4.8M (peak: 5.1M)
        CPU: 39ms
     CGroup: /system.slice/catalog-indexer.service
             └─1818 /usr/bin/python3 /opt/catalog-indexer/worker.py

Dec 20 05:47:23 Miko-server systemd[1]: Started catalog-indexer.service - Catalog Indexing Worker.
rikka@Miko-server:~$ cat /opt/catalog-indexer/worker.py 
#!/usr/bin/env python3
import os
import signal
import time
from datetime import datetime, timezone
from pathlib import Path

STATE_DIR = Path('/var/lib/catalog-indexer')
LOG_FILE = Path('/var/log/catalog-indexer/worker.log')
HEARTBEAT_FILE = STATE_DIR / 'last_progress'


def log(message: str) -> None:
    timestamp = datetime.now(timezone.utc).isoformat(timespec='seconds')
    with LOG_FILE.open('a', encoding='utf-8') as stream:
        stream.write(f'{timestamp} pid={os.getpid()} {message}\n')


def process_catalog_batch(batch_number: int) -> None:
    # A small, harmless workload representing an indexing batch.
    time.sleep(2)
    HEARTBEAT_FILE.write_text(
        datetime.now(timezone.utc).isoformat(timespec='seconds') + '\n',
        encoding='utf-8',
    )
    log(f'completed indexing batch {batch_number}')


def main() -> None:
    signal.signal(signal.SIGTERM, lambda *_: raise_system_exit())
    log('catalog indexing worker started')
    batch_number = 0
    while True:
        batch_number += 1
        process_catalog_batch(batch_number)


def raise_system_exit() -> None:
    raise SystemExit(0)


if __name__ == '__main__':
    main()
rikka@Miko-server:~$ ls /var/ | grep log
log
rikka@Miko-server:~$ ls /var/log/catalog-indexer/worker.log 
/var/log/catalog-indexer/worker.log
rikka@Miko-server:~$ cat /var/log/catalog-indexer/worker.log 
2026-12-20T05:47:23+00:00 pid=1818 catalog indexing worker started
2026-12-20T05:47:26+00:00 pid=1818 completed indexing batch 1
rikka@Miko-server:~$ ls /var/lib/catalog-indexer/
last_progress
rikka@Miko-server:~$ cat /var/lib/catalog-indexer/last_progress 
2026-12-20T05:47:26+00:00
rikka@Miko-server:~$ systemctl status catalog-indexer
● catalog-indexer.service - Catalog Indexing Worker
     Loaded: loaded (/etc/systemd/system/catalog-indexer.service; enabled; preset: enabled)
     Active: active (running) since Sun 2026-12-20 05:47:23 UTC; 10min ago
 Invocation: 8ca35202efed4e78bc9367e3e903cbb4
   Main PID: 1818 (python3)
      Tasks: 1 (limit: 1889)
     Memory: 4.8M (peak: 5.1M)
        CPU: 39ms
     CGroup: /system.slice/catalog-indexer.service
             └─1818 /usr/bin/python3 /opt/catalog-indexer/worker.py

Dec 20 05:47:23 Miko-server systemd[1]: Started catalog-indexer.service - Catalog Indexing Worker.
rikka@Miko-server:~$ cat /proc/1818/cgroup
0::/system.slice/catalog-indexer.service
rikka@Miko-server:~$ cd /sys/fs/cgroup/system.slice/catalog-indexer.service
rikka@Miko-server:/sys/fs/cgroup/system.slice/catalog-indexer.service$ 
rikka@Miko-server:/sys/fs/cgroup/system.slice/catalog-indexer.service$ for f in memory.max memory.high memory.current cpu.max cpu.stat pids.max pids.current io.max; do
>   if [ -r "$f" ]; then
>     printf '\n--- %s ---\n' "$f"
>     cat "$f"
>   fi
> done

--- memory.max ---
max

--- memory.high ---
max

--- memory.current ---
5136384

--- cpu.max ---
max 100000

--- cpu.stat ---
usage_usec 39443
user_usec 26893
system_usec 12550
nice_usec 0
core_sched.force_idle_usec 0
nr_periods 0
nr_throttled 0
throttled_usec 0
nr_bursts 0
burst_usec 0

--- pids.max ---
1889

--- pids.current ---
1
rikka@Miko-server:/sys/fs/cgroup/system.slice/catalog-indexer.service$ cd -
/home/rikka
rikka@Miko-server:~$ ls /var/lib/catalog-indexer
last_progress
rikka@Miko-server:~$ namei -l /var/lib/catalog-indexer
f: /var/lib/catalog-indexer
drwxr-xr-x root root /
drwxr-xr-x root root var
drwxr-xr-x root root lib
drwxr-xr-x root root catalog-indexer
rikka@Miko-server:~$ which finspect
/home/rikka/.local/bin/finspect
rikka@Miko-server:~$ sudo /home/rikka/.local/bin/finspect 1818
[sudo: authenticate] Password:             
FINSpect · PID 1818

PROCESS
  python3 (1818) · stopped · root
  User: 0 (EUID: 0, SUID: 0)
  Group: 0 (EGID: 0, SGID: 0)
  Executable: /usr/bin/python3.14
  Command: /usr/bin/python3 /opt/catalog-indexer/worker.py
  Working directory: /opt/catalog-indexer
  Started: 2026-12-20 05:47:23

RESOURCE
  CPU: 0.0%
  Memory: 12.2 MiB (0.7%)
  Threads: 1
  File descriptors: 3
  I/O: Read 0.0 B · Written 8.0 KiB

NETWORK
  Network Namespace: 4026531833
  No network connections found

FILE DESCRIPTORS
  Total: 3
  Character devices: 1
  Sockets: 2

PROCESS TREE
  Parent: systemd (1)
  CGroup: 0::/system.slice/catalog-indexer.service

  Ancestors
    └─ systemd (1)
  Status: running
rikka@Miko-server:~$ sudo systemctl start catalog-indexer
rikka@Miko-server:~$ systemctl status catalog-indexer
● catalog-indexer.service - Catalog Indexing Worker
     Loaded: loaded (/etc/systemd/system/catalog-indexer.service; enabled; preset: enabled)
     Active: active (running) since Sun 2026-12-20 05:47:23 UTC; 20min ago
 Invocation: 8ca35202efed4e78bc9367e3e903cbb4
   Main PID: 1818 (python3)
      Tasks: 1 (limit: 1889)
     Memory: 4.8M (peak: 5.1M)
        CPU: 39ms
     CGroup: /system.slice/catalog-indexer.service
             └─1818 /usr/bin/python3 /opt/catalog-indexer/worker.py

Dec 20 05:47:23 Miko-server systemd[1]: Started catalog-indexer.service - Catalog Indexing Worker.
rikka@Miko-server:~$ journalctl -u catalog-indexer.service
Dec 20 05:47:23 Miko-server systemd[1]: Started catalog-indexer.service - Catalog Indexing Worker.
rikka@Miko-server:~$ systemctl cat catalog-indexer.service
# /etc/systemd/system/catalog-indexer.service
[Unit]
Description=Catalog Indexing Worker
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/catalog-indexer
ExecStart=/usr/bin/python3 /opt/catalog-indexer/worker.py
Restart=on-failure
RestartSec=3
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
rikka@Miko-server:~$ ps aux | grep indexer
root        1818  0.0  0.7  20432 12476 ?        Ts   05:47   0:00 /usr/bin/python3 /opt/catalog-indexer/worker.py
rikka       2274  0.0  0.1   6716  2644 pts/0    S+   06:11   0:00 grep --color=auto indexer
rikka@Miko-server:~$ kill -CONT 1818
-bash: kill: (1818) - Operation not permitted
rikka@Miko-server:~$ sudo kill -CONT 1818
rikka@Miko-server:~$ ps aux | grep indexer
root        1818  0.0  0.7  20432 12480 ?        Ss   05:47   0:00 /usr/bin/python3 /opt/catalog-indexer/worker.py
rikka       2295  0.0  0.1   6716  2680 pts/0    S+   06:13   0:00 grep --color=auto indexer
rikka@Miko-server:~$ ls /var/log/catalog-indexer
worker.log
rikka@Miko-server:~$ cat /var/log/catalog-indexer/worker.log 
2026-12-20T05:47:23+00:00 pid=1818 catalog indexing worker started
2026-12-20T05:47:26+00:00 pid=1818 completed indexing batch 1
2026-12-20T06:13:13+00:00 pid=1818 completed indexing batch 2
2026-12-20T06:13:15+00:00 pid=1818 completed indexing batch 3
2026-12-20T06:13:19+00:00 pid=1818 completed indexing batch 4
2026-12-20T06:13:25+00:00 pid=1818 completed indexing batch 5
2026-12-20T06:13:27+00:00 pid=1818 completed indexing batch 6
2026-12-20T06:13:35+00:00 pid=1818 completed indexing batch 7
2026-12-20T06:13:37+00:00 pid=1818 completed indexing batch 8
2026-12-20T06:13:46+00:00 pid=1818 completed indexing batch 9
2026-12-20T06:14:00+00:00 pid=1818 completed indexing batch 10
2026-12-20T06:14:02+00:00 pid=1818 completed indexing batch 11
2026-12-20T06:14:05+00:00 pid=1818 completed indexing batch 12
rikka@Miko-server:~$ ls /var/lib/catalog-indexer
last_progress
rikka@Miko-server:~$ cat /var/lib/catalog-indexer/last_progress 
2026-12-20T06:14:31+00:00
rikka@Miko-server:~$ 
```
