# Task 100 — HA HOME

Activity 1: HAOS VM2222 installation is deferred. No VM creation, disk changes or guest restart is implemented.

Activity 2: connect the existing authenticated media SMB share `Backups` to HAOS as native Supervisor backup storage. No Survey, no separate audit mode.

- HOME PVE .220, HAOS VM2222, Media VM2223 / .223. The network prefix and canonical owner are resolved from the runner and private site declaration.
- Reuse the existing owner_admin credential record on the media ZFS pool. No new accounts, passwords, services or exports. Secrets are not printed; Ansible no_log and QGA stdin protect the payload.
- Use the native Supervisor mounts API via the existing QGA and CLI identity. Reuse a matching mount, refuse conflicting names, reload an unavailable existing mount. Do not delete existing mounts.
- Verify the actual mounted CIFS filesystem, write/read/remove only a uniquely named temporary probe, and confirm Supervisor active state.
- The first backup mount may become the default automatically under native Supervisor behavior; this task does not explicitly change the default, backup schedule, retention or existing backup archives.
- No CORE changes. Task 37 remains independent.
- If the existing credential has drifted, fail rather than resetting Samba. No existing passwords are rotated.
- Real HOME acceptance requires a successful Semaphore run on existing VM2222 and VM2223.
