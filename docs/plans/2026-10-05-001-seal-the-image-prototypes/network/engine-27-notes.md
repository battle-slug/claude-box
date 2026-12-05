# Docker Engine 27 vs 28: the `# ExtServers:` forms

This file used to hold a verbatim copy of Docker's Engine 27 release notes. The plan relies
on Docker's source code rather than the notes, so the copy was replaced with links.

Docker writes a `# ExtServers:` comment into a container's `/etc/resolv.conf` on
user-defined networks, listing the upstream resolvers its embedded DNS server forwards to.
An entry prints as `host(<ip>)` when the server dials that upstream from the host's network
namespace, and as a bare `<ip>` when it dials from the container's namespace, where the
box's own firewall applies. Which upstreams get which form changed between engine versions:

- Engine 27:
  [`libnetwork/internal/resolvconf/resolvconf.go` at v27.3.1](https://github.com/moby/moby/blob/v27.3.1/libnetwork/internal/resolvconf/resolvconf.go)
  uses `host(<ip>)` only for loopback (and some IPv6) upstreams, so an ordinary host
  resolver prints as a bare `<ip>`.
- Engine 28:
  [the same file at v28.0.0](https://github.com/moby/moby/blob/v28.0.0/libnetwork/internal/resolvconf/resolvconf.go)
  uses `host(<ip>)` for every upstream taken from the host, and a bare `<ip>` only for
  servers set with `--dns` or daemon.json `dns`.

Release notes: [Engine 27](https://docs.docker.com/engine/release-notes/27/),
[Engine 28](https://docs.docker.com/engine/release-notes/28/). What the plan does with
each form is decision D3 in
[the seal-the-image plan](../../2026-10-05-001-feat-seal-the-image-plan.md).
