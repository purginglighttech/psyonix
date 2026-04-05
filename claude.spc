Here’s a phase-based specification for Claude to implement the OS. Each phase is self-contained, testable, and builds on the previous one.

---

Project: Purging Light OS (PLOS)

License & Metadata

· License: MIT
· Copyright: 2026 Purging Light Technologies and Contributors
· Language: Zig (nightly)
· Target Architectures: x86_64, RISC‑V (RV64), ARM64
· Boot: UEFI stub → kernel
· Kernel role: hardware ABI only, no drivers, no filesystem
· LibOS role: drivers, filesystem, syscall implementation, process model
· Default FS: XFS‑inspired (written in Zig)
· Build output: ISO in out/iso/ after each successful build

---

Phase 0 – Toolchain & Build Infrastructure

Goal: Reproducible build, ISO generation, cross‑platform compilation.

Deliverables:

· build.zig with targets: x86_64, riscv64, aarch64
· UEFI stub (minimal) that loads the kernel as a UEFI application
· ISO builder in Zig (using mkisofs/xorriso or pure Zig UEFI ISO writer)
· Output directory: out/iso/plos-<arch>-<date>.iso
· Script/zig build step to run QEMU on the generated ISO (for quick testing)

Acceptance:

· zig build -Dtarget=x86_64 produces a bootable ISO
· ISO boots in OVMF (QEMU) to a “Hello from PLOS kernel” message

---

Phase 1 – Minimal Kernel (Hardware ABI)

Goal: Kernel does only ABI for hardware access. No scheduling, no drivers, no FS.

Deliverables:

· UEFI stub → kernel entry point
· Kernel exports a stable ABI (syscall interface) for:
  · mmio_map(addr, size) -> virt_addr
  · pci_scan(callback)
  · interrupt_request(irq, handler)
  · dma_alloc(size) -> phys + virt
· Kernel maintains a simple capability‑like permission model (per‑caller)
· Single CPU, no preemption yet

LibOS (separate binary / module):

· Uses kernel ABI to detect hardware
· Prints PCI device list via kernel

Acceptance:

· Kernel + LibOS prints PCI devices on all three emulated arches
· No page faults, no triple faults

---

Phase 2 – Modular LibOS + Driver Framework

Goal: LibOS loads drivers as dynamic modules (.plos format). Kernel unchanged.

Deliverables:

· Driver API (init, probe, remove, IRQ handler registration)
· Built‑in drivers in LibOS:
  · NVMe (virtio‑blk fallback)
  · virtio‑net (for later networking)
  · UART (debug console)
· Driver discovery: PCI class/subclass matching
· Module loader (ELF subset) for .plos drivers

Acceptance:

· NVMe/virtio‑blk driver enumerates block device
· Console output through UART driver

---

Phase 3 – XFS‑inspired Filesystem (Pure Zig)

Goal: Userspace‑visible FS with crash consistency.

Deliverables (XFS‑like features):

· B+tree for extents/inodes
· Journaling (log)
· Allocation groups
· Extended attributes (stub)
· POSIX permissions (uid/gid/mode)
· Filesystem operations: open/close/read/write/mkdir/unlink
· fsck tool (userspace)

Layout (on block device from Phase 2):

```
[superblock] [AG 0] [AG 1] ... [log]
```

Acceptance:

· Create FS on virtio‑blk device
· Write/read files > 1GB
· Reboot + replay log → consistent

---

Phase 4 – Process Model & Syscall ABI

Goal: POSIX process model (fork/exec/wait), but kernel still minimal — LibOS implements most of it.

Deliverables:

· Kernel adds: create_process(entry, stack, caps), yield, exit
· LibOS implements:
  · fork() (copy‑on‑write via kernel mmu helpers)
  · execve() (ELF loader)
  · waitpid(), getpid()
  · Signal delivery (basic)
· Syscall dispatch: kernel traps → LibOS handler

Acceptance:

· Spawn a second process that prints “hello”
· fork() parent and child run concurrently

---

Phase 5 – Shell + Coreutils (Built‑in)

Goal: Interactive shell with common commands as built‑ins (no separate binaries yet).

Deliverables – built into shell binary:

· cd, pwd, ls, cat, echo, mkdir, rm, cp, mv
· chmod, chown, ps, kill
· diff (from diffutils spec)
· objdump / readelf subset (from binutils spec)
· Pipeline support: cmd1 | cmd2
· Redirection: >, >>, <

Acceptance:

· Boot → shell prompt
· ls / shows mounted FS
· echo foo | cat prints foo

---

Phase 6 – Networking Stack (User‑space LibOS)

Goal: TCP/IP stack in LibOS, not kernel.

Deliverables:

· virtio‑net driver
· ARP, IPv4, ICMP, UDP, TCP (stateful)
· Socket syscalls: socket/bind/listen/accept/connect/send/recv
· DNS resolver

Acceptance:

· ping external IP
· wget over HTTP

---

Phase 7 – Multi‑Arch & SMP

Goal: Run on all three arches + multiple cores.

Deliverables:

· Architecture‑specific kernel ABI shims (page tables, interrupt routing)
· SMP boot (kernel launches APs, LibOS manages work distribution)
· Spinlocks + RCU in kernel (for ABI data structures)

Acceptance:

· Boot on real hardware: x86_64 PC, RISC‑V HiFive, ARM64 Raspberry Pi
· sysbench‑like CPU burn on all cores

---

Phase 8 – Gaming Subsystem

Goal: Low‑latency input, audio, GPU memory access.

Deliverables:

· LibOS game API: allocate_framebuffer(), submit_command_buffer()
· Simple GPU driver (VESA or virtio‑gpu)
· Audio (HDA or virtio‑sound)
· Game controller (USB HID)
· Example game: Pong with VSync

Acceptance:

· Pong runs at 60 FPS, audio beeps on paddle hit

---

Phase 9 – Security & Sandboxing

Goal: Capsicum‑like capability model + seccomp‑style filtering.

Deliverables:

· Kernel ABI extended with capability tokens
· LibOS enforces: process can’t access FS without FS_READ capability
· System call filter per process (allow‑list)
· Optional: signed driver modules

Acceptance:

· Process without NET_SOCKET capability cannot connect()

---

Phase 10 – POSIX & XSI Certification Prep

Goal: 100% POSIX.1‑2017 + XSI conformance.

Deliverables:

· All mandatory POSIX syscalls, stdio, threads (pthread)
· XSI extensions: shared memory, message queues, semaphores
· Full bc, dc, ed, cron, vi (or port busybox‑like)
· Run POSIX test suite (Open Group’s VSX or LTP)

Acceptance:

· LTP passes with zero failures

---

Build & Test Workflow (per phase)

Each phase’s PR must:

1. zig build -Dtarget=<triple> test (unit tests in Zig)
2. zig build iso → ISO in out/iso/
3. Boot ISO in QEMU (OVMF for x86_64, EDK2 for ARM/RISC‑V)
4. Run smoke test suite (shell script inside PLOS)

Example smoke test:

```sh
# from PLOS shell
mkfs.xfs /dev/vda
mount /dev/vda /mnt
echo "hello" > /mnt/file
cat /mnt/file
diff /mnt/file <(echo "hello")
```

---

Directory Structure (Suggested)

```
plos/
├── kernel/               # Minimal ABI
│   ├── x86_64/
│   ├── riscv64/
│   ├── arm64/
│   └── abi.zig
├── libos/                # Drivers, FS, networking, syscall impl
│   ├── drivers/
│   ├── fs/xfs/
│   ├── net/
│   └── syscall.zig
├── userspace/            # Shell, coreutils, binutils, diffutils
│   ├── shell/
│   ├── coreutils/
│   ├── binutils/
│   └── diffutils/
├── build.zig
├── iso_builder.zig
└── out/iso/              # Generated ISOs (gitignored)
```

---

Claude Implementation Notes

· Zig nightly features: use @extern, @alignCast, @ptrFromInt freely.
· UEFI stub: use std.os.uefi + custom .efi loader.
· No heap in kernel – LibOS manages memory via kernel ABI.
· ISO builder: start with xorriso invocation, later replace with pure Zig UEFI ISO writer.
· Testing: QEMU with -bios OVMF.fd for x86_64; -M virt for ARM/RISC‑V.

---

Do you want me to expand any single phase into a detailed, Claude‑ready implementation spec (with function signatures, struct layouts, and error codes)?