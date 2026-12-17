# Linux Performance Incident - Troubleshooting Report

## 1. Incident Overview

**Issue:** Server performance degradation  
**Environment:** Ubuntu Server VM  
**Symptoms:**
- High CPU usage across all cores.
- High system CPU (`sy`) usage.
- Elevated load average.
- Server responsiveness degraded.

## 2. Investigation

### Step 1: Monitor System Resources

Used `top` and `btop` to inspect system performance.

Observations:
- CPU usage was unusually high.
- System CPU usage was around 53-56%.
- Load average was elevated.
- Four Bash processes appeared to consume significant CPU resources.

### Step 2: Identify Resource-Consuming Processes

Used:

```bash
ps aux --sort=%cpu | tail -n 10
```

Identified four suspicious Bash processes running as root, each consuming approximately 11% CPU.

### Step 3: Inspect Process Details

Used FinSpect to inspect one of the suspicious processes.

Initial attempt without root privileges failed due to permission restrictions when accessing `/proc`.

Running FinSpect through its absolute path with `sudo` resolved the executable lookup issue.

Collected information:
- Executable: `/usr/bin/bash`
- Parent process: PID 1731
- Ancestor: systemd (PID 1)
- Child process: `sha256sum`
- CPU usage reported by FinSpect: 0.0% during inspection.

### Step 4: Inspect Process Hierarchy

Used:

```bash
ps -Af | grep bash
```

Identified the process hierarchy:

```text
systemd (PID 1)
└── bash (PID 1731)
    ├── bash (PID 1733)
    ├── bash (PID 1734)
    ├── bash (PID 1735)
    └── bash (PID 1736)
```

### Step 5: Investigate Process Behavior

Attempted to terminate one worker process.

The process disappeared successfully, but the remaining workers continued running.

Inspected the parent script:

```bash
cat /usr/local/sbin/performance-lab-workers
```

Found an infinite loop repeatedly executing `printf` and `sha256sum` through a pipeline.

### Step 6: Investigate Process Respawning

Terminated the parent process.

New parent and worker PIDs appeared shortly afterward.

This indicated that another component was supervising and restarting the process.

### Step 7: Root Cause Identification

The workload was launched by a systemd service configured with:

- `Restart=always`
- `RestartSec=2`

The service continuously restarted the workload whenever its main process exited.

The repeated worker execution generated substantial CPU and kernel overhead.

## 3. Findings

**Root cause:** An unintended background workload managed by systemd.

**Contributing behavior:**
- Four persistent worker processes.
- Infinite execution loops.
- Repeated pipeline and process creation.
- Automatic service restart.

## 4. Remediation Attempt

Removed the worker script and terminated the parent process.

The running processes continued after the script was deleted because deleting an executable file does not automatically terminate processes that are already running.

After terminating the parent, the service could no longer successfully launch the missing script.

**Important:** This was not a proper service cleanup. The systemd unit itself still needed to be stopped and removed.

## 5. Lessons Learned

- A PID belongs to a process, not directly to an executable or systemd service.
- A service can supervise multiple processes.
- Killing a process does not necessarily stop its supervisor from restarting it.
- Removing an executable does not terminate existing processes.
- Process hierarchy and cgroup information help identify process ownership.
- FinSpect's first CPU sampling result may not represent actual ongoing CPU consumption.

## 6. Missed Areas and Improvements

- **Systemd investigation:** Did not initially inspect systemd units or identify the service responsible for restarting the workload.
- **Cgroup inspection:** Did not inspect `/proc/<PID>/cgroup` to correlate the process with its systemd unit.
- **Service configuration:** Did not inspect `Restart`, `ExecStart`, and other unit properties during the initial investigation.
- **CPU analysis:** Could have investigated the relationship between high system CPU usage and repeated process creation more directly.
- **Process inspection:** FinSpect reported 0.0% CPU, but this was not cross-checked immediately against `ps` or repeated CPU samples.
- **Remediation:** Removed the executable and killed the parent instead of stopping the systemd service first.
- **Post-incident validation:** Did not complete a proper verification of service state, remaining processes, CPU usage, and system responsiveness.

**Next improvement:** Investigate process ownership through systemd and cgroups before attempting to terminate suspicious processes. Always validate the system after remediation.

## 7. Troubleshooting Command
```bash
top - 23:36:08 up 8 min,  1 user,  load average: 5.03, 3.13, 1.34
Tasks: 152 total,   3 running, 148 sleeping,   0 stopped,   1 zombie
%Cpu0  : 15.5 us, 55.7 sy,  0.0 ni, 28.4 id,  0.3 wa,  0.0 hi,  0.0 si,  0.0 st 
%Cpu1  : 17.1 us, 55.5 sy,  0.0 ni, 27.1 id,  0.3 wa,  0.0 hi,  0.0 si,  0.0 st 
%Cpu2  : 16.8 us, 55.1 sy,  0.0 ni, 28.1 id,  0.0 wa,  0.0 hi,  0.0 si,  0.0 st 
%Cpu3  : 18.4 us, 55.3 sy,  0.0 ni, 25.9 id,  0.3 wa,  0.0 hi,  0.0 si,  0.0 st 
%Cpu4  : 16.3 us, 53.4 sy,  0.0 ni, 29.9 id,  0.3 wa,  0.0 hi,  0.0 si,  0.0 st 
%Cpu5  : 17.3 us, 54.0 sy,  0.0 ni, 28.4 id,  0.3 wa,  0.0 hi,  0.0 si,  0.0 st 
MiB Mem :   1641.1 total,    807.7 free,    447.1 used,    533.4 buff/cache     
MiB Swap:      0.0 total,      0.0 free,      0.0 used.   1194.1 avail Mem 

    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND                      
   1733 root      20   0    7536   3956   3692 S  11.6   0.2   0:33.86 bash                         
   1734 root      20   0    7536   3980   3716 S  11.3   0.2   0:33.73 bash                         
   1736 root      20   0    7536   4276   4012 S  11.3   0.3   0:33.65 bash                         
   1735 root      20   0    7536   4156   3888 S  11.0   0.2   0:33.50 bash                         
     14 root      20   0       0      0      0 S   0.3   0.0   0:00.12 ksoftirqd/0                  
     15 root      20   0       0      0      0 I   0.3   0.0   0:01.26 rcu_preempt                  
     30 root      rt   0       0      0      0 S   0.3   0.0   0:00.26 migration/2                  
     42 root      rt   0       0      0      0 S   0.3   0.0   0:00.26 migration/4                  
     43 root      20   0       0      0      0 S   0.3   0.0   0:00.12 ksoftirqd/4                  
     44 root      20   0       0      0      0 I   0.3   0.0   0:00.80 kworker/4:0-events           
     71 root      20   0       0      0      0 I   0.3   0.0   0:01.02 kworker/2:1-events           
     96 root      20   0       0      0      0 I   0.3   0.0   0:01.08 kworker/5:1-events           
    104 root      20   0       0      0      0 I   0.3   0.0   0:00.95 kworker/3:2-events           
rikka@Miko-server:~$ ps aux --sort=%cpu | tail -n 10
root          71  0.2  0.0      0     0 ?        I    23:27   0:01 [kworker/2:1-events]
root         354  0.2  0.0      0     0 ?        I    23:27   0:01 [kworker/1:4-events]
root          96  0.2  0.0      0     0 ?        I    23:27   0:01 [kworker/5:1-events]
root          15  0.2  0.0      0     0 ?        I    23:27   0:01 [rcu_preempt]
root           1  0.3  0.9  25848 16732 ?        Ss   23:27   0:02 /usr/lib/systemd/systemd --switched-root --system --deserialize=56
root      322821  0.7  2.8 502508 47332 ?        Ssl  23:34   0:02 /usr/libexec/fwupd/fwupd
root        1735 11.7  0.2   7536  4156 ?        S    23:31   0:54 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 3
root        1736 11.7  0.2   7536  4276 ?        S    23:31   0:54 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 4
root        1734 11.8  0.2   7536  3980 ?        R    23:31   0:54 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 2
root        1733 11.8  0.2   7536  3956 ?        S    23:31   0:54 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 1
rikka@Miko-server:~$ finspect 1733
[Errno 13] Permission denied: '/proc/1733/ns/net'
rikka@Miko-server:~$ sudo finspect 1733
[sudo: authenticate] Password:             
sudo: 'finspect': command not found
rikka@Miko-server:~$ finspect --version
usage: finspect [-h] [-l [FILTER]] [-c CATEGORY [CATEGORY ...]] [-o FORMAT] [--depth DEPTH] [--pager | --no-pager] [PID]
finspect: error: unrecognized arguments: --version
rikka@Miko-server:~$ sudo -u rikka -- finspect 1733
sudo: 'finspect': command not found
rikka@Miko-server:~$ sudo -u rikka -- finspect ^C33
rikka@Miko-server:~$ which finspect
/home/rikka/.local/bin/finspect
rikka@Miko-server:~$ sudo /home/rikka/.local/bin/finspect 1733
FINSpect · PID 1733

PROCESS
  bash (1733) · sleeping · root
  User: 0 (EUID: 0, SUID: 0)
  Group: 0 (EGID: 0, SGID: 0)
  Executable: /usr/bin/bash
  Command: bash -c 
        worker_id="$1"
        while :; do
            printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null
        done
     performance-lab-worker 1
  Working directory: /
  Started: 2026-12-16 23:31:25

RESOURCE
  CPU: 0.0%
  Memory: 3.9 MiB (0.2%)
  Threads: 1
  File descriptors: 3
  I/O: Read 0.0 B · Written 0.0 B

NETWORK
  Network Namespace: 4026531833
  No network connections found

FILE DESCRIPTORS
  Total: 4
  Character devices: 1
  Pipes: 1
  Sockets: 2

PROCESS TREE
  Parent: bash (1731)
  Ancestors
    └─ bash (1731)
    └─ systemd (1)
  Children (1)
    └─ PID 1130449
  Status: running
rikka@Miko-server:~$ ps -Af | grep bash
rikka       1418    1417  0 23:27 pts/0    00:00:00 -bash
root        1731       1  0 23:31 ?        00:00:00 bash /usr/local/sbin/performance-lab-workers
root        1733    1731 11 23:31 ?        00:01:16 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 1
root        1734    1731 11 23:31 ?        00:01:16 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 2
root        1735    1731 11 23:31 ?        00:01:15 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 3
root        1736    1731 11 23:31 ?        00:01:16 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 4
rikka    1191387    1418  0 23:42 pts/0    00:00:00 grep --color=auto bash
rikka@Miko-server:~$ kill 1733
-bash: kill: (1733) - Operation not permitted
rikka@Miko-server:~$ sudo kill 1733
rikka@Miko-server:~$ ps -Af | grep bash
rikka       1418    1417  0 23:27 pts/0    00:00:00 -bash
root        1731       1  0 23:31 ?        00:00:00 bash /usr/local/sbin/performance-lab-workers
root        1734    1731 11 23:31 ?        00:01:28 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 2
root        1735    1731 11 23:31 ?        00:01:27 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 3
root        1736    1731 11 23:31 ?        00:01:27 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 4
rikka    1374148    1418  0 23:43 pts/0    00:00:00 grep --color=auto bash
rikka@Miko-server:~$ cat /usr/local/sbin/performance-lab-workers 
#!/usr/bin/env bash
set -Eeuo pipefail

# Four persistent workers with a distinctive argv marker for reliable validation.
for worker in 1 2 3 4; do
    bash -c '
        worker_id="$1"
        while :; do
            printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null
        done
    ' performance-lab-worker "${worker}" &
done

wait
rikka@Miko-server:~$ sudo kill 1731
rikka@Miko-server:~$ ps -Af | grep bash
rikka       1418    1417  0 23:27 pts/0    00:00:00 -bash
root     1467719       1  0 23:44 ?        00:00:00 bash /usr/local/sbin/performance-lab-workers
root     1467720 1467719 11 23:44 ?        00:00:00 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 1
root     1467721 1467719 10 23:44 ?        00:00:00 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 2
root     1467722 1467719 11 23:44 ?        00:00:00 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 3
root     1467723 1467719 11 23:44 ?        00:00:00 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 4
rikka    1469617    1418  0 23:44 pts/0    00:00:00 grep --color=auto bash
rikka@Miko-server:~$ sudo kill 1467719
rikka@Miko-server:~$ ps -Af | grep bash
rikka       1418    1417  0 23:27 pts/0    00:00:00 -bash
root     1601594       1  0 23:46 ?        00:00:00 bash /usr/local/sbin/performance-lab-workers
root     1601595 1601594 11 23:46 ?        00:00:00 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 1
root     1601596 1601594 11 23:46 ?        00:00:00 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 2
root     1601597 1601594 10 23:46 ?        00:00:00 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 3
root     1601598 1601594 11 23:46 ?        00:00:00 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 4
rikka    1603159    1418  0 23:46 pts/0    00:00:00 grep --color=auto bash
rikka@Miko-server:~$ sudo rm /usr/local/sbin/performance-lab-workers
rikka@Miko-server:~$ ls !$
ls /usr/local/sbin/performance-lab-workers
ls: cannot access '/usr/local/sbin/performance-lab-workers': No such file or directory
rikka@Miko-server:~$ ps -Af | grep bash
rikka       1418    1417  0 23:27 pts/0    00:00:00 -bash
root     1601594       1  0 23:46 ?        00:00:00 bash /usr/local/sbin/performance-lab-workers
root     1601595 1601594 11 23:46 ?        00:00:06 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 1
root     1601596 1601594 11 23:46 ?        00:00:05 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 2
root     1601597 1601594 11 23:46 ?        00:00:06 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 3
root     1601598 1601594 11 23:46 ?        00:00:06 bash -c          worker_id="$1"         while :; do             printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null         done      performance-lab-worker 4
rikka    1691850    1418  0 23:46 pts/0    00:00:00 grep --color=auto bash
rikka@Miko-server:~$ sudo kill 1601594
rikka@Miko-server:~$ ps -Af | grep bash
rikka       1418    1417  0 23:27 pts/0    00:00:00 -bash
rikka    1715709    1418  0 23:47 pts/0    00:00:00 grep --color=auto bash
rikka@Miko-server:~$ 
```
