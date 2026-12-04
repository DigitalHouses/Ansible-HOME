# Ansible-HOME developer rules

Only DigitalHouses/Ansible-HOME scope: HOME/office sites, never central
dh-core operations. Follow ANSIBLE_STANDARDS.md; native Ansible only,
no custom Python in roles/tasks without user approval.
Never commit private site manifests or credentials. Do not change running
Cloudflare, PBS or guests merely for a repository cutover.
Verify Git -> Semaphore template/repository/inventory mapping before task runs.
Current CF task 15 and 32 continue until the agreed task 70 is implemented.
For all new HAOS tasks follow mandatory S23.1: one normal run checks,
converges only necessary changes and verifies the actual result. No redundant
audit/apply modes, surveys or confirmations; no unnecessary restarts.

## Shared DigitalHouses engineering standard

Authorized DigitalHouses developers (human and AI): before managed changes, read the current [Unified Development Standard](https://github.com/DigitalHouses/Ansible-DEV/blob/main/docs/standards/DEVELOPMENT_STANDARD.md) in Ansible-DEV/main and follow it together with applicable repository-local technical rules. Retrieve with authorized GitHub access, for example `gh api -H 'Accept: application/vnd.github.raw+json' repos/DigitalHouses/Ansible-DEV/contents/docs/standards/DEVELOPMENT_STANDARD.md?ref=main`. Do not rely on stale copies. Resolve conflicts explicitly; do not silently override the shared standard. If authorized access is missing, report the blocker before DigitalHouses-managed changes or release. Public outside contributions remain subject to public instructions and maintainer review.

Use the smallest sufficient change, native tools/APIs, product-local checks, immutable releases and actual verification. Do not expand scope, add infrastructure or change running customer systems without authorization. Record tests, evidence and blockers. Never publish from Draft or fabricate a passing check. Do not expose credentials or private source.

Read the mandatory [Native Tools First](https://github.com/DigitalHouses/Ansible-DEV/blob/main/docs/standards/NATIVE_TOOLS_STANDARD.md) and local Ansible standards.
