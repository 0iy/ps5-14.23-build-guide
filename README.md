# PS5 14.23 Payload Build Guide

Fix for the **silent payload crash** on PS5 firmware 14.23: every self-built payload crashes before `main()` when linked against the pre-built `crt1.o` from the [PS5 Payload SDK](https://github.com/ps5-payload-dev/sdk) v0.50 release ZIP.

## The problem

The SDK release ZIP ships a `crt1.o` that was compiled with **clang 22**. Its `__kernel_init` function is 2920 bytes and fails to discover kernel offsets on firmware 14.23. The result: the runtime linker (`__rtld_init`) cannot resolve GOT symbols from the loaded `.sprx` libraries, so every external function call jumps to address 0 and the payload crashes before `main()` is ever reached.

The official CI pipelines (for [ftpsrv](https://github.com/ps5-payload-dev/ftpsrv), [websrv](https://github.com/ps5-payload-dev/websrv), etc.) do **not** use the release ZIP's `crt1.o`. They clone the SDK source and build `crt1.o` from source with **clang 18**, producing a 3830-byte `__kernel_init` that works on 14.23.

Pre-built release ELFs from these repos work fine. Only payloads you compile yourself against the release ZIP are affected.

## Comparison

| `crt1.o` source | `__kernel_init` size | Compiler in `.comment` | Works on 14.23? |
|---|---|---|---|
| SDK v0.50 release ZIP | 2920 bytes | `clang 22.1.2` | No |
| SDK source, built with clang-18 | 3830 bytes | `clang 18.1.3` | Yes |
| SDK v0.35 release ZIP | 2432 bytes | `clang 18.1.3` | No |

## The fix

Build `crt1.o` from the SDK source with clang-18, then drop it into the release ZIP's `target/lib/` directory. The script below does this automatically.

### Quick fix (Linux / WSL)

```bash
# Install clang-18 and lld-18 if not present
sudo apt-get install -y clang-18 lld-18

# Clone SDK source
git clone --depth=1 https://github.com/ps5-payload-dev/sdk.git /tmp/ps5-sdk-src

# Build crt1.o (the libc build may fail — that's OK, crt1.o builds first)
cd /tmp/ps5-sdk-src
make -C crt install DESTDIR=/tmp/ps5-sdk-out 2>&1 || true

# Verify the fix
readelf -s /tmp/ps5-sdk-out/user/homebrew/lib/crt1.o | grep __kernel_init
# Should show ~3830 bytes, NOT 2920

# Install into your SDK
cp /tmp/ps5-sdk-out/user/homebrew/lib/crt1.o \
   $PS5_PAYLOAD_SDK/target/lib/crt1.o
```

### Included script

[`fix-crt1.sh`](fix-crt1.sh) automates this: it clones the SDK source, builds `crt1.o` with clang-18, verifies the `__kernel_init` size, and installs it into your SDK.

```bash
./fix-crt1.sh /path/to/ps5-payload-sdk
```

## How to verify

After rebuilding your payload, check that it has the correct `__kernel_init`:

```bash
readelf -s your-payload.elf | grep __kernel_init
```

- 3800+ bytes = good (source-built with clang-18)
- 2920 bytes = broken (release ZIP, clang-22)
- 2432 bytes = broken (SDK v0.35, too old for 14.23)

## Root cause details

The PS5 Payload SDK's `crt1.o` contains `__kernel_init`, which discovers kernel data structure offsets at payload startup. It uses these offsets to set up kernel read/write primitives, which the runtime linker (`__rtld_init`) then uses to resolve external symbols (the `R_X86_64_GLOB_DAT` relocations in the payload's GOT).

When `__kernel_init` is compiled with clang 22, the resulting machine code is more compact (2920 bytes vs 3830 bytes). This compacted code apparently fails to correctly traverse the kernel's data structures on firmware 14.23, causing `__rtld_init` to leave all GOT entries at zero. The first call to any libc or libkernel function then jumps to NULL.

The issue was identified by comparing a known-working pre-built `ftpsrv` v0.23 (from CI, `__kernel_init` = 3813 bytes) against a self-built copy from the same source (`__kernel_init` = 2920 bytes). The only difference was `crt1.o`.

## Affected firmware

Confirmed affected: **14.23**. Earlier 14.xx versions may also be affected. Firmware 13.xx and below use different kernel offsets and may not be impacted.

## Credits

- [ps5-payload-dev](https://github.com/ps5-payload-dev) — PS5 Payload SDK, elfldr, ftpsrv, and the entire homebrew ecosystem
- [Fenix46](https://github.com/Fenix46) — kstuff-ng 14.23 fork (ElKerninoStuff), whose working build helped isolate the issue
- [EchoStretch](https://github.com/EchoStretch) — kstuff-ng
- [sleirsgoevy](https://github.com/sleirsgoevy) — original kstuff
- ElNino exploit authors

## License

This guide and the fix script are released under the [MIT License](LICENSE).
