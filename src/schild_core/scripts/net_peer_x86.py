#!/usr/bin/env python3
# Copyright (C) 2026 Aleksandr Irganov
# SPDX-License-Identifier: GPL-2.0-only
#
# Schild TCB -- deterministic host-side network peer for the x86_64 e1000
# (82540EM) guest net stack, mirroring the ARM64 virtio-net peer
# (arm64/ada/net_peer.py).  It speaks the framing of QEMU's `-netdev socket`
# backend:
#
#     uint32_be(frame_length) || frame[frame_length]
#
# and drives the guest's passive ARP / ICMP / TCP(HTTP) server:
#   * ARP request  who-has 192.168.50.200  -> guest answers with an ARP reply
#   * ICMP echo    to   192.168.50.200     -> guest answers with an echo reply
#   * TCP connect  to   192.168.50.200:80  -> guest answers HTTP/1.0 200 + FIN
#
# The peer emits traffic on a fixed schedule (deterministic order and content);
# the companion runner polls the guest's UART log for the corresponding
# in-guest markers, so the peer does not need to gate on its own observations.

import socket
import struct
import sys
import threading
import time

PEER_MAC = bytes([0x52, 0x54, 0x00, 0x12, 0x34, 0x99])
GUEST_MAC = bytes([0x52, 0x54, 0x00, 0x12, 0x34, 0x56])
PEER_IP = (192, 168, 50, 1)
GUEST_IP = (192, 168, 50, 200)

ETH_IPV4 = 0x0800
ETH_ARP = 0x0806

# Peer's TCP client parameters (deterministic).
CLIENT_PORT = 43210
SERVER_PORT = 80
CLIENT_ISN = 0x12344321
HTTP_REQUEST = b"GET / HTTP/1.0\r\nHost: schild\r\n\r\n"


def _csum(data):
    if len(data) % 2:
        data += b"\x00"
    total = sum(struct.unpack("!%dH" % (len(data) // 2), data))
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    return (~total) & 0xFFFF


def _ipb(ip):
    return bytes(ip)


def eth_frame(dst, src, ethertype, payload):
    return dst + src + struct.pack("!H", ethertype) + payload


def ipv4(src, dst, proto, payload, ident=0):
    total = 20 + len(payload)
    hdr = struct.pack("!BBHHHBBH4s4s", 0x45, 0, total, ident, 0, 64, proto,
                      0, _ipb(src), _ipb(dst))
    hdr = hdr[:10] + struct.pack("!H", _csum(hdr)) + hdr[12:]
    return hdr + payload


def tcp(src, dst, sport, dport, seq, ack, flags, payload=b""):
    seg = struct.pack("!HHIIBBHHH", sport, dport, seq, ack, 0x50, flags,
                      8192, 0, 0) + payload
    ph = _ipb(src) + _ipb(dst) + struct.pack("!BBH", 0, 6, len(seg))
    c = _csum(ph + seg)
    return seg[:16] + struct.pack("!H", c) + seg[18:]


def _ip_frame(dst_ip, proto, payload):
    return eth_frame(GUEST_MAC, PEER_MAC, ETH_IPV4,
                     ipv4(PEER_IP, dst_ip, proto, payload))


def arp_request():
    body = struct.pack("!HHBBH", 1, 0x0800, 6, 4, 1) + PEER_MAC \
        + _ipb(PEER_IP) + b"\x00" * 6 + _ipb(GUEST_IP)
    return eth_frame(b"\xff" * 6, PEER_MAC, ETH_ARP, body)


def icmp_echo(seq=1):
    echo = struct.pack("!BBHHH", 8, 0, 0, 0x1234, seq) + b"schild-x86-net"
    body = bytes([8, 0]) + struct.pack("!H", _csum(echo)) + echo[4:]
    return _ip_frame(GUEST_IP, 1, body)


def _parse_frame(frame):
    """Return a short human-readable description of one Ethernet frame."""
    if len(frame) < 14:
        return "short(%d)" % len(frame)
    etype = struct.unpack("!H", frame[12:14])[0]
    if etype == ETH_ARP and len(frame) >= 42:
        op = struct.unpack("!H", frame[20:22])[0]
        spa = ".".join(str(b) for b in frame[28:32])
        tpa = ".".join(str(b) for b in frame[38:42])
        return "ARP op=%d spa=%s tpa=%s" % (op, spa, tpa)
    if etype == ETH_IPV4 and len(frame) >= 34:
        proto = frame[23]
        src = ".".join(str(b) for b in frame[26:30])
        dst = ".".join(str(b) for b in frame[30:34])
        if proto == 1 and len(frame) >= 38:
            return "IPv4/ICMP type=%d src=%s dst=%s" % (frame[34], src, dst)
        if proto == 6 and len(frame) >= 54:
            sport, dport = struct.unpack("!HH", frame[34:38])
            seq, ack = struct.unpack("!II", frame[38:46])
            flags = frame[47]
            return "IPv4/TCP sport=%d dport=%d seq=%u ack=%u flags=0x%02x" \
                % (sport, dport, seq, ack, flags)
        return "IPv4 proto=%d src=%s dst=%s" % (proto, src, dst)
    return "ethertype=0x%04x" % etype


class TcpClient:
    """Minimal TCP client state machine for the guest's :80 server."""

    def __init__(self, peer):
        self.peer = peer
        self.state = "idle"        # idle -> syn_sent -> established -> done
        self.guest_seq = 0
        self.guest_ack = 0
        self.syn_time = 0.0

    def _send_tcp(self, sport, dport, seq, ack, flags, payload=b""):
        seg = tcp(PEER_IP, GUEST_IP, sport, dport, seq, ack, flags, payload)
        frame = _ip_frame(GUEST_IP, 6, seg)
        # Pad to the 60-byte Ethernet minimum: the guest's IPv4 total-length
        # field still delimits the real TCP payload, so trailing zeros are
        # ignored by the parser.
        if len(frame) < 60:
            frame += b"\x00" * (60 - len(frame))
        self.peer._send(frame)

    def start(self):
        now = time.time()
        if self.state == "idle":
            self.state = "syn_sent"
            self.syn_time = now
            print("[peer] TX TCP SYN -> 192.168.50.200:80", flush=True)
            self._send_tcp(CLIENT_PORT, SERVER_PORT, CLIENT_ISN, 0, 0x02)
        elif self.state == "syn_sent" and now - self.syn_time > 2.0:
            self.syn_time = now
            print("[peer] TX TCP SYN (retry) -> 192.168.50.200:80", flush=True)
            self._send_tcp(CLIENT_PORT, SERVER_PORT, CLIENT_ISN, 0, 0x02)

    def on_tcp(self, sport, dport, seq, ack, flags, payload):
        if dport != CLIENT_PORT or sport != SERVER_PORT:
            return
        if self.state == "syn_sent" and (flags & 0x12) == 0x12:
            self.guest_seq = seq
            self.state = "established"
            # ACK the SYN-ACK, then send the HTTP GET.
            print("[peer] TX TCP ACK + HTTP GET", flush=True)
            self._send_tcp(CLIENT_PORT, SERVER_PORT,
                           CLIENT_ISN + 1, self.guest_seq + 1, 0x10)
            self._send_tcp(CLIENT_PORT, SERVER_PORT,
                           CLIENT_ISN + 1, self.guest_seq + 1, 0x18,
                           HTTP_REQUEST)
        elif self.state == "established" and (flags & 0x01):
            # Server FIN -> ACK it to close cleanly.
            self._send_tcp(CLIENT_PORT, SERVER_PORT,
                           CLIENT_ISN + 1 + len(HTTP_REQUEST),
                           seq + 1, 0x10)
            self.state = "done"


class NetPeer:
    def __init__(self, port, do_tcp=True, interval=0.5):
        self.port = port
        self.do_tcp = do_tcp
        self.interval = interval
        self.tcp_client = TcpClient(self)
        self.arp_reply_seen = False
        self.conn = None

    def serve(self, stop_event):
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", self.port))
        srv.listen(1)
        srv.settimeout(0.5)
        print("[peer] listening on 127.0.0.1:%d" % self.port, flush=True)
        conn = None
        while not stop_event.is_set():
            try:
                conn, _ = srv.accept()
                break
            except socket.timeout:
                continue
        if conn is None:
            srv.close()
            return
        print("[peer] QEMU connected", flush=True)
        self.conn = conn
        conn.settimeout(0.2)
        buf = b""
        next_tx = 0.0
        seq = 1
        while not stop_event.is_set():
            # Read + dispatch all queued frames.
            try:
                chunk = conn.recv(4096)
            except socket.timeout:
                chunk = b""
            except OSError:
                chunk = b""
            if chunk:
                buf += chunk
                while len(buf) >= 4:
                    length = struct.unpack("!I", buf[:4])[0]
                    if len(buf) < 4 + length:
                        break
                    frame = buf[4:4 + length]
                    buf = buf[4 + length:]
                    self._dispatch(frame)
            # Periodic deterministic traffic.
            now = time.time()
            if now >= next_tx:
                self._send(arp_request())
                print("[peer] TX ARP request (who-has 192.168.50.200)",
                      flush=True)
                self._send(icmp_echo(seq))
                print("[peer] TX ICMP echo -> 192.168.50.200 (seq=%d)" % seq,
                      flush=True)
                seq += 1
                if self.do_tcp and self.arp_reply_seen:
                    self.tcp_client.start()
                next_tx = now + self.interval
            time.sleep(0.02)
        conn.close()
        srv.close()

    def _send(self, frame):
        self.conn.sendall(struct.pack("!I", len(frame)) + frame)

    def _dispatch(self, frame):
        desc = _parse_frame(frame)
        print("[peer] RX %s" % desc, flush=True)
        if len(frame) < 14:
            return
        etype = struct.unpack("!H", frame[12:14])[0]
        if etype == ETH_ARP and len(frame) >= 42:
            op = struct.unpack("!H", frame[20:22])[0]
            if op == 2:
                self.arp_reply_seen = True
            return
        if etype != ETH_IPV4 or len(frame) < 34:
            return
        proto = frame[23]
        if proto == 6 and len(frame) >= 54:
            sport, dport = struct.unpack("!HH", frame[34:38])
            seq, ack = struct.unpack("!II", frame[38:46])
            flags = frame[47]
            ihl = (frame[14] & 0x0F) * 4
            total = struct.unpack("!H", frame[16:18])[0]
            tcp_off = 14 + ihl
            doff = (frame[tcp_off + 12] >> 4) * 4
            plen = total - ihl - doff
            payload = frame[tcp_off + doff:tcp_off + doff + plen]
            self.tcp_client.on_tcp(sport, dport, seq, ack, flags, payload)


def run(port, stop_event, do_tcp=True):
    NetPeer(port, do_tcp).serve(stop_event)


def main():
    port = 5555
    do_tcp = True
    if len(sys.argv) > 1:
        port = int(sys.argv[1])
    if len(sys.argv) > 2 and sys.argv[2] == "--no-tcp":
        do_tcp = False
    stop = threading.Event()
    run(port, stop, do_tcp)


if __name__ == "__main__":
    main()
