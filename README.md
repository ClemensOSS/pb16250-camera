# Dell PB16250 camera on Debian 13

Camera drivers and an on-demand PipeWire provider for the Dell Pro 16 Plus
PB16250 (OV05C10). Requires Debian 13 amd64 and kernel 7.3.4 or newer;
7.3.4+deb13-amd64 is the tested reference.

Choose one installation method:

- [From source](manual/README.md): numbered scripts build and install the stack.
- [From Debian packages](manual/packages.md): install a complete local runtime set.
  Package builds passed checks; target installation and hardware testing remain.

Do not mix installation methods. The camera LED is not a reliable privacy
indicator; use the physical privacy shutter.

References: [camera checks](manual/checks.md), [scripts](manual/scripts.md),
[source and patch provenance](manual/sources.md),
[building Debian packages, CI and releases](manual/packaging.md), and
[packaging research](manual/debian-packaging-survey.md).

Intel checkouts, builds and local packages are excluded from Git.

Run the non-privileged checks from the repository root:

```sh
python3 -m unittest discover -s tests -v
```

## Contributing

Contributions are welcome: fixes, packaging for other distributions, and
support for other laptops that can reuse these drivers (Intel IPU6 cameras,
OV05C10 sensors). I only actively maintain the Debian packages for Debian 13
with the backports kernel, so packaging for other systems needs someone to
keep it working.

## AI usage

Everything authored in this repository (scripts, packaging, local patches,
CI and documentation) was made with an AI coding assistant (Claude, by
Anthropic, in Claude Code), directed by the maintainer; the manuals record
what has been tested on the PB16250. Third-party sources, such as Intel's
repositories and the kernel snapshots, are not AI-written. The model used
for the initial import is not recorded; later commits name the model in
their `Co-Authored-By:` trailer.
