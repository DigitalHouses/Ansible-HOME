# Task 100 — HA HOME

Activity 1: Create installs the official board-specific stable OVA image from Home Assistant with the published SHA256 digest. The target VMID must be absent; no guest is ever destroyed. HOME VM2222 receives the canonical .222 address, 2 vCPU, 4 GiB RAM, 64 GiB local-lvm, UEFI, QGA and autostart. TEST VM2299 is restricted to serzhan-home, 2 vCPU, 2 GiB RAM, 32 GiB local-lvm, DHCP, no passthrough or autostart. TEST never runs production backup storage tasks. Both verify actual HAOS network and HTTP onboarding. Create stops safely if insufficient host RAM; partial VM is preserved, never erased. Update never creates/resizes/disconnects disks. HAOS onboarding and restoring an existing HA configuration remain separate operator decisions.

Activity 2: connect the existing authenticated media SMB share `Backups` to HAOS as native Supervisor backup storage. Create / Update (Update default); explicit HOME / TEST target during isolated installation acceptance, no separate audit mode.

- HOME PVE .220, HAOS VM2222, Media VM2223 / .223. The network prefix and canonical owner are resolved from the runner and private site declaration.
- Reuse the existing owner_admin credential record on the media ZFS pool. No new accounts, passwords, services or exports. Secrets are not printed; Ansible no_log and QGA stdin protect the payload.
- Use the native Supervisor mounts API via the existing QGA and CLI identity. Reuse a matching mount, refuse conflicting names, reload an unavailable existing mount. Do not delete existing mounts.
- Verify the actual mounted CIFS filesystem, write/read/remove only a uniquely named temporary probe, and confirm Supervisor active state.
- The first backup mount may become the default automatically under native Supervisor behavior; this task does not explicitly change the default, backup schedule, retention or existing backup archives.
- No CORE changes. Task 37 remains independent.
- If the existing credential has drifted, fail rather than resetting Samba. No existing passwords are rotated.
- Real HOME acceptance requires a successful Semaphore run on existing VM2222 and VM2223.

## Activity 3 — native daily automatic backups

Live HOME acceptance (2026-11-30): Core 2026.11.3 exposes `hassio.Backups` via `backup/agents/info`. The existing native daily schedule at 04:45 local time, 10-day retention, backup password, local agent and content selection were preserved. Added the protected `hassio.Backups` agent to automatic backup destinations via native Core WebSocket `backup/config/update`, and verified with `backup/config/info`. Next run was 2026-12-01 04:45 Asia/Almaty. This is a live configuration, not yet automated in the playbook: Core's backup configuration API requires an authenticated WebSocket client; no new app or runtime dependency should be introduced solely for that. For a fresh deployment, set this through HA Settings → System → Backups → automatic backup settings. The external PostgreSQL Recorder database is not included in the HAOS archive; its backup remains a separate infrastructure responsibility. No existing archives were explicitly deleted and no restore was initiated.

## Future installation profile and credentials

Task 99 saves separate HOME / TEST profiles into native Semaphore Variable Group `Empty` environment variables `DH_HA_SETTINGS_HOME` / `DH_HA_SETTINGS_TEST`. It does not touch any guest. Task 05 accepts optional owner and technical administrator passwords for HOME and separately for TEST; no passwords in Git or task 99. Empty secret inputs retain existing values. Native HAOS hostname is `ha-<owner_slug>` (`-test` for TEST), and mDNS is announced on the actual primary interface; resolution is verified from PVE. Existing production Update does not rename the working HAOS. The mandatory technical account is `serzhan_admin`, not owner; owner is individual. No common password across sites. Onboarding account creation and native automatic backup configuration are a subsequent integration step; no changes to existing accounts or archive encryption have been made by this commit.

### Native onboarding
Task 100 uses the selected profile and task 05 secrets; initial owner through native onboarding REST, technical administrator via the native authenticated WebSocket API; separate credentials, no password rotation, no direct .storage writes, no extra packages. API traffic stays in the selected HAOS guest via QGA stdin. Existing production Update remains untouched. Both actual account login and four onboarding steps are verified. Backup integration for TEST is separate until the test share is prepared.

### Native HTTP proxy and standard port
HAOS HOME and TEST use native port 80. Task 100 uses the actual HOME PVE address as the narrow trusted proxy (/32), preserves all existing HTTP settings and trusted proxies, stages the change using Core HTTP WebSocket API, verifies forwarded HTTP from PVE, then promotes the verified pending config. Native Core restart occurs only when a configuration change is required; native automatic rollback protects an unconfirmed change. No Cloudflare route or tunnel is created by task 100; publishing and mTLS remain task 70. Existing production with working forwarded HTTP and no new administrator credential is not restarted. No direct .storage edits.

### Initial settings and TEST acceptance (2026-12-01)
Semaphore run 309 verified native HTTP proxy staging, actual forwarded HTTP 200 and promotion on isolated VM2299. Run 311 verified Core internal URL on actual guest IP and port 80, Home Zone radius 100 m, Asia/Almaty, Zigbee2MQTT and DigitalHouses store repositories. New disk SSD emulation and discard are Create-only; real fresh Create acceptance is still required. Existing Update never changes disks.

Under S26, Packages remain blocked: HA Core 2026.11.3 loads packages from the YAML configuration and no supported enabling API was identified. Do not write configuration.yaml or .storage as a workaround.

TEST backup destination must be separate SMB share Backups-test (native HA mount name Backups_test), never production Backups. Media VM2223 currently has only Backups, and Samba uses file configuration with registry shares disabled. Do not change the running Samba configuration or attach the production share to TEST to bypass this blocker. The TEST-only Core API backup step configures daily 04:45, 10 days, no password protection, local agent plus the isolated test agent when available; preserve existing backup content selection. Reports SMB=PENDING until the separate agent exists. This is not full SMB acceptance. Existing production backup policy and archives remain untouched.
