#!/usr/bin/env python3
"""enet_udp_relay.py -- UDP relay in front of an ENet host that counts ENet
retransmits on the wire (scale round 4 item 4, T145-SYN-4BFK9).

Why a relay: Godot's ENetPacketPeer statistics expose RTT and packet loss,
but no retransmit counter. ENet retransmits a reliable command by resending
the same command with the same (channelID, reliableSequenceNumber); this
relay forwards every datagram unchanged and counts duplicate reliable
commands seen on the wire for each direction and ENet peer endpoint. It
keeps one upstream UDP socket per guest endpoint because ENet identifies
peers by UDP source address (all guests cannot share one upstream socket).

Protocol model (verified against Godot 4.7.2 ENet traffic):
  Packet header: 2 bytes peerID (big-endian; bit 15 = sentTime present,
  bit 14 = compressed). If bit 15 is set, 2 more bytes of sentTime follow
  (so the header is 4 bytes; otherwise 2 bytes).
  Then one or more commands until the datagram ends. Command header
  (4 bytes): command byte (bits 7-6 flags: 0x80 acknowledge, 0x40
  unsequenced; bits 5-0 type), channelID byte, reliableSequenceNumber
  uint16 big-endian.
  Command sizes:
    1 ACKNOWLEDGE 8, 2 CONNECT 48, 3 VERIFY_CONNECT 44, 4 DISCONNECT 8,
    5 PING 4, 6 SEND_RELIABLE 6+len(off+4), 7 SEND_UNRELIABLE 8+len(off+6),
    8 SEND_FRAGMENT 24+len(off+6), 9 SEND_UNSEQUENCED 8+len(off+6),
    10 BANDWIDTH_LIMIT 12, 11 THROTTLE_CONFIGURE 16,
    12 SEND_UNRELIABLE_FRAGMENT 24+len(off+6).
  A reliable command is type 6 or 8. A retransmit is a reliable command
  whose (direction, peer UDP endpoint, channelID, reliableSequenceNumber)
  was already seen recently (window 32768 reliable commands, so 16-bit wrap
  is not counted as a retransmit). Unparseable datagrams are counted as
  unparsed and are still forwarded unchanged; forwarding never depends on
  parsing.

Usage:
  python3 scripts/enet_udp_relay.py --listen-host 0.0.0.0 --listen-port 19000 \
    --target-host 127.0.0.1 --target-port 18320 --seconds 120 \
    [--drop-first-reliable] [--result-file /path/relay.result]

Prints `RELAY READY pid=... listen=... target=...` after bind, and on
--seconds expiry or SIGTERM/SIGINT prints one `RELAY RESULT ...` line.
"""
import argparse
import os
import select
import signal
import socket
import sys
import time

MAX_RELIABLE_WINDOW = 32768

# Fixed command sizes (bytes, including the 4-byte command header).
FIXED_CMD_SIZE = {
    1: 8,    # ACKNOWLEDGE
    2: 48,   # CONNECT (4-byte header + 48)
    3: 44,   # VERIFY_CONNECT
    4: 8,    # DISCONNECT
    5: 4,    # PING
    10: 12,  # BANDWIDTH_LIMIT (incoming + outgoing bandwidth)
    11: 16,  # THROTTLE_CONFIGURE
}
# Commands whose size is base + dataLength; offset of uint16 dataLength.
LEN_CMD = {
    6: (6, 4),    # SEND_RELIABLE
    7: (8, 6),    # SEND_UNRELIABLE
    8: (24, 6),   # SEND_FRAGMENT
    9: (8, 6),    # SEND_UNSEQUENCED
    12: (24, 6),  # SEND_UNRELIABLE_FRAGMENT
}
RELIABLE_CMD = (6, 8)


class Relay:
    def __init__(self, args):
        self.args = args
        self.running = True
        self.guest_addrs = set()
        self.debug = os.environ.get("RELAY_DEBUG", "") == "1"
        self.guest_packets = 0
        self.host_packets = 0
        self.guest_bytes = 0
        self.host_bytes = 0
        self.reliable_guest = 0
        self.reliable_host = 0
        self.retx_guest = 0
        self.retx_host = 0
        self.unparsed = 0
        self.dropped = 0
        self.dropped_dir = "none"
        self.seen = {}
        self.rel_counter = 0

    def parse_packet(self, data):
        """Parse one ENet datagram into peer id and command tuples
        (type, channel, reliableSequenceNumber), or None when it does not
        parse cleanly."""
        n = len(data)
        if n < 2:
            return None
        word = (data[0] << 8) | data[1]
        off = 4 if (word & 0x8000) else 2
        if off > n:
            return None
        cmds = []
        while off < n:
            if off + 4 > n:
                return None
            cmd_byte = data[off]
            cmd_type = cmd_byte & 0x3F
            channel = data[off + 1]
            seq = (data[off + 2] << 8) | data[off + 3]
            if cmd_type in FIXED_CMD_SIZE:
                size = FIXED_CMD_SIZE[cmd_type]
            elif cmd_type in LEN_CMD:
                base, len_off = LEN_CMD[cmd_type]
                if off + len_off + 2 > n:
                    return None
                dlen = (data[off + len_off] << 8) | data[off + len_off + 1]
                size = base + dlen
            else:
                return None
            if size < 4 or off + size > n:
                return None
            cmds.append((cmd_type, channel, seq))
            off += size
        return {"peer_id": word & 0x0FFF, "word": word, "cmds": cmds}

    def count_commands(self, parsed, direction, peer_key):
        reliable = 0
        retransmits = 0
        for cmd_type, channel, seq in parsed["cmds"]:
            if cmd_type not in RELIABLE_CMD:
                continue
            reliable += 1
            self.rel_counter += 1
            # ENet reliable sequence numbers are per peer and channel, so the
            # peer's UDP endpoint is part of the identity (each ENet socket is
            # one peer; the relay's upstream socket maps host replies to it).
            key = (direction, peer_key, channel, seq)
            first = self.seen.get(key)
            if first is not None and (self.rel_counter - first) <= MAX_RELIABLE_WINDOW:
                retransmits += 1
            else:
                self.seen[key] = self.rel_counter
        return reliable, retransmits

    def run(self):
        args = self.args
        listen_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        listen_sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listen_sock.bind((args.listen_host, args.listen_port))
        listen_sock.setblocking(False)
        target = (args.target_host, args.target_port)
        deadline = time.monotonic() + float(args.seconds)
        print("RELAY READY pid=%d listen=%s:%d target=%s:%d" % (
            os.getpid(), args.listen_host, args.listen_port,
            args.target_host, args.target_port), flush=True)
        # One upstream UDP socket per guest endpoint: ENet identifies peers by
        # UDP source address, so all guests cannot share one upstream socket.
        upstreams = {}
        upstream_owner = {}
        try:
            while self.running and time.monotonic() < deadline:
                socks = [listen_sock] + list(upstreams.values())
                ready, _, _ = select.select(socks, [], [], 0.1)
                for sock in ready:
                    if sock is listen_sock:
                        data, gaddr = sock.recvfrom(65535)
                        up = upstreams.get(gaddr)
                        if up is None:
                            up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                            up.setblocking(False)
                            upstreams[gaddr] = up
                            upstream_owner[up.fileno()] = gaddr
                        from_guest = True
                        direction = "guest"
                        addr = gaddr
                        self.guest_addrs.add(gaddr)
                        self.guest_packets += 1
                        self.guest_bytes += len(data)
                    else:
                        data, taddr = sock.recvfrom(65535)
                        from_guest = False
                        direction = "host"
                        addr = upstream_owner.get(sock.fileno())
                        self.host_packets += 1
                        self.host_bytes += len(data)
                    parsed = self.parse_packet(data)
                    if parsed is None:
                        self.unparsed += 1
                        if self.debug and self.unparsed <= 12:
                            print("RELAY UNPARSED dir=%s len=%d hex=%s" % (
                                direction, len(data), data[:64].hex()), flush=True)
                    else:
                        rel, retx = self.count_commands(parsed, direction, addr)
                        if direction == "guest":
                            self.reliable_guest += rel
                            self.retx_guest += retx
                        else:
                            self.reliable_host += rel
                            self.retx_host += retx
                        types = [c[0] for c in parsed["cmds"]]
                        if self.debug and self.guest_packets + self.host_packets <= 40:
                            print("RELAY PKT dir=%s len=%d word=%04x cmds=%s from=%s" % (
                                direction, len(data), parsed["word"], types, addr), flush=True)
                    drop = False
                    if parsed is not None and any(c[0] in RELIABLE_CMD for c in parsed["cmds"]) \
                            and args.drop_first_reliable and self.dropped == 0:
                        drop = True
                        self.dropped = 1
                        self.dropped_dir = direction
                    if drop:
                        continue
                    if from_guest:
                        up.sendto(data, target)
                    elif addr is not None:
                        listen_sock.sendto(data, addr)
        finally:
            listen_sock.close()
            for up in upstreams.values():
                up.close()
            self.print_result()

    def result_line(self):
        return (
            "RELAY RESULT pid=%d seconds=%.1f guest_packets=%d host_packets=%d "
            "guest_bytes=%d host_bytes=%d reliable_guest_to_host=%d "
            "reliable_host_to_guest=%d enet_retransmits=%d "
            "retransmit_guest_to_host=%d retransmit_host_to_guest=%d "
            "unparsed_packets=%d dropped_for_test=%d dropped_dir=%s"
        ) % (
            os.getpid(), float(self.args.seconds), self.guest_packets,
            self.host_packets, self.guest_bytes, self.host_bytes,
            self.reliable_guest, self.reliable_host,
            self.retx_guest + self.retx_host, self.retx_guest,
            self.retx_host, self.unparsed, self.dropped, self.dropped_dir)

    def print_result(self):
        line = self.result_line()
        print(line, flush=True)
        if self.args.result_file:
            try:
                with open(self.args.result_file, "w", encoding="ascii") as handle:
                    handle.write(line + "\n")
            except OSError:
                pass


def main():
    parser = argparse.ArgumentParser(description="ENet UDP relay with wire retransmit counting")
    parser.add_argument("--listen-host", default="0.0.0.0")
    parser.add_argument("--listen-port", type=int, required=True)
    parser.add_argument("--target-host", default="127.0.0.1")
    parser.add_argument("--target-port", type=int, required=True)
    parser.add_argument("--seconds", type=float, default=120.0)
    parser.add_argument("--drop-first-reliable", action="store_true")
    parser.add_argument("--result-file", default="")
    args = parser.parse_args()
    relay = Relay(args)

    def _stop(_signum, _frame):
        relay.running = False

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)
    relay.run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
