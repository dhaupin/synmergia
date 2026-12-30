# T145-SYN-4BFK9 -- Real-internet test pending receipt (scale round 4 item 4)

Task key: T145-SYN-4BFK9. Status: **PENDING / NOT MEASURED / NOT CLAIMED**.

The scale round 4 item 4 real-internet test waits on a second cloud runner with
a public IPv4 address. It has not been run over the internet yet. No
real-internet RTT, ENet retransmit or join-pacing number exists, and none is
claimed. The full item 4 report is
[`T145-SYN-4BFK9_NET_SCALE_ROUND4_ITEM4_REAL_NETWORK.md`](./T145-SYN-4BFK9_NET_SCALE_ROUND4_ITEM4_REAL_NETWORK.md);
this receipt records the pending test and the exact steps to finish it.

## What is already built and validated

The real-network path is built and merged (PR #453, `cairn` at `bb81aac4`):

- Guests dial a configurable host: `nm_scale_client.gd --host=<addr>` (default
  `127.0.0.1`) and sample ENet RTT via `ENetPacketPeer.PEER_ROUND_TRIP_TIME`
  after `ping()` (plus packet loss and RTT fields in `CLIENT RESULT`).
- The mesh broker separates dial (`MESH_BROKER_HOST`) from listen
  (`MESH_BROKER_BIND`), so broker addresses can be non-loopback.
- [`scripts/net_real_harness.sh`](../../scripts/net_real_harness.sh) has
  `both`, `host` and `guest` modes. `host` runs the ENet host plus one UDP
  relay port per guest process (default 4 relay ports for 100 clients at 25
  peers per process); `guest` runs the guest processes and reports RTT and
  join/connect pacing.
- [`scripts/enet_udp_relay.py`](../../scripts/enet_udp_relay.py) forwards UDP
  unchanged and parses ENet commands to count reliable commands and wire
  retransmits (duplicate reliable command sequence numbers per direction,
  endpoint and channel).

Validated only on this runner's non-loopback eth0 `10.90.253.90` (same runner,
not a WAN link):

- `both`, 8 clients, 10 s: PASS. RTT p50/p99/max 17 / 31 / 33 ms over 392
  samples, loss 0.00%, join p50 53 ms, connect 6 ms, relay 231 reliable
  host-to-guest commands, 0 retransmits, 0 unparsed packets; host tick p99
  11.18 ms, 0/200 over 50 ms.
- Forced-drop self-test, 2 clients, 8 s: PASS. Dropping 1 reliable datagram
  produced `enet_retransmits=1` (host-to-guest), 39 reliable host-to-guest
  commands, 0 unparsed. This proves the relay counts a real ENet retransmit.
- `host` and `guest` split modes worked locally on the same runner (4 clients,
  2 guest processes): both PASS. A clean local link shows 0 retransmits as
  expected; the forced-drop test proves the counter.

## Why it is pending

This task has one cloud runner only. Its eth0 is `10.90.253.90/32` behind NAT;
its egress public IP from `api.ipify.org` is `147.135.105.86`. Binding the
public address fails (`Errno 99`, not a local address); TCP to a listener via
`147.135.105.86` is refused immediately (`Errno 111`, no inbound mapping). A
host+guest split attempt with `HOST_ADDR=147.135.105.86` (4 clients, 2 guest
processes, 6 s, relay ports 19130-19131) printed `HOST SIDE READY`, then ended
with 0 joins, 72 guest connect retries, 0 relay packets/bytes both directions,
0 reliable commands and 0 retransmits; both sides exited 1. Log (untracked):
`artifacts/lookover/net_real_public_attempt.log`.

No loopback or local-eth0 number is presented as a real-internet number.

## What is needed

1. A second cloud runner for the guest side with outbound UDP.
2. A publicly reachable IPv4 on the host runner (public NIC or port forward).
3. Inbound UDP open on the host runner for `RELAY_PORT..RELAY_PORT+N-1`, where
   `N = ceil(CLIENTS / PEERS_PER_PROC)` (for `CLIENTS=100`,
   `PEERS_PER_PROC=25`, `RELAY_PORT=19000`: UDP `19000-19003`).
4. The same repo commit on both runners (`bb81aac4` or later `cairn`).

ENet `PORT` stays local to the host runner; the relay forwards to
`127.0.0.1:PORT`. No GUI is needed: both sides run headless Godot and Python.
The main agent can run these commands when the two runners are available.

## Exact two-runner commands

```sh
# Host runner (prints [netreal] HOST SIDE READY, then waits for guests):
CLIENTS=100 PEERS_PER_PROC=25 RELAY_PORT=19000 SECONDS=30 \
  HOST_ADDR=HOST_PUBLIC_IP sh scripts/net_real_harness.sh host

# Guest runner, start after HOST SIDE READY:
HOST_ADDR=HOST_PUBLIC_IP RELAY_PORT=19000 CLIENTS=100 PEERS_PER_PROC=25 \
  SECONDS=30 CHURN=0 STAGGER_MS=0 sh scripts/net_real_harness.sh guest
```

Replace `HOST_PUBLIC_IP` with the host runner's public IPv4. Both sides must
use the same `CLIENTS`, `PEERS_PER_PROC`, `SECONDS` and `RELAY_PORT`.

For a join-pacing variant under churn, use the same commands with `CHURN=1`
on both sides (or `STAGGER_MS=100` for paced arrivals) and keep the same
`CLIENTS`, `PEERS_PER_PROC`, `SECONDS` and `RELAY_PORT`.

## What to record when the test runs

- Guest RTT p50/p99/max in ms and sample count per guest process (ENet
  `PEER_ROUND_TRIP_TIME`), plus packet loss max.
- Relay `enet_retransmits` total and split by direction, with packet/byte
  counts both ways, reliable command counts both ways, and unparsed count.
  On a loss-free internet path expect 0 retransmits; the forced-drop self-test
  proves the counter works when loss occurs. Note: guest-to-host app traffic
  currently has no reliable commands (world state is host-to-guest reliable),
  so guest-to-host retransmits are expected to be 0 unless reliable guest
  traffic is added.
- Host and guest join/connect pacing p50/p99/max, join/leave counts, guest
  failures, host first/last join relative to `HOST SIDE READY`.
- Host tick budget: p50/p99/max and ticks over 50 ms.
- PASS/FAIL from both roles; save logs under `TMPDIR` with `KEEP_LOGS=1`.

## Limits

- 50 shards x 100 = 5,000 real clients is still NOT run and NOT claimed. This
  pending receipt covers only the item 4 second-host internet test.
- Until the two-runner commands run on separate hosts over the public
  internet, item 4's real-internet half stays open and this receipt stays
  pending.
