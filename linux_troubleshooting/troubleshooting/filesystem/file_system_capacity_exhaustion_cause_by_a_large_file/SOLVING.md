# SOLVING

## Incident #001: Filesystem Capacity Exhaustion Caused by a Large Filler File

### 1. Problem Identification

I started the investigation by running `df -h` to inspect filesystem capacity and identify which filesystem was running out of space.

The output revealed that `/dev/loop6`, mounted at `/srv/app-data`, had reached 100% disk usage. This explained why the application could no longer write new data to the directory.

### 2. Investigation

I continued the investigation using `du` and `ls` to identify files or directories consuming the most storage space.

The results showed that `fill.bin` was consuming nearly the entire filesystem capacity.

I examined several details:

- The first character in the `ls -l` output was `-`, indicating that the object was a regular file.
- The file was owned by `root:root`.
- I used `xxd` to inspect the beginning of the file and found that its contents consisted of `00` bytes.

### 3. Root Cause Analysis

Based on the investigation and the lab context, `fill.bin` was an intentionally generated filler file designed to consume filesystem capacity.

Since the file did not contain application data that needed to be preserved, it was identified as the direct cause of the filesystem exhaustion.

### 4. Impact Assessment

The `/dev/loop6` filesystem had reached 100% capacity. As a result, the application could no longer write new data to `/srv/app-data`.

Previously stored data remained readable.

### 5. Recovery Action

After confirming that `fill.bin` was an unnecessary filler file, I decided to remove it.

I executed the following command:

```bash
sudo rm /srv/app-data/fill.bin
```

This removed the file responsible for excessive storage consumption.

### 6. Verification

After performing the recovery action, I ran `du` and `df -h` again to verify that storage capacity had been restored.

The results confirmed that:

- Filesystem usage dropped from 100% to 1%.
- Approximately 219 MB of free space became available.
- The `/srv/app-data` directory was no longer occupied by the filler file.

I confirmed that the filesystem exhaustion issue had been resolved and that the filesystem had regained sufficient capacity to accept new write operations.

The incident was therefore marked as **resolved**.
